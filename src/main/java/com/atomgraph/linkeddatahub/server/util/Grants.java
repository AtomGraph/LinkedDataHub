/**
 *  Copyright 2026 Martynas Jusevičius <martynas@atomgraph.com>
 *
 *  Licensed under the Apache License, Version 2.0 (the "License");
 *  you may not use this file except in compliance with the License.
 *  You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 *  Unless required by applicable law or agreed to in writing, software
 *  distributed under the License is distributed on an "AS IS" BASIS,
 *  WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 *  See the License for the specific language governing permissions and
 *  limitations under the License.
 *
 */
package com.atomgraph.linkeddatahub.server.util;

import com.atomgraph.linkeddatahub.vocabulary.ACL;
import com.atomgraph.spinrdf.vocabulary.SPIN;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.function.Supplier;
import org.apache.jena.graph.Node;
import org.apache.jena.graph.NodeFactory;
import org.apache.jena.graph.Triple;
import org.apache.jena.query.QuerySolution;
import org.apache.jena.query.ResultSet;
import org.apache.jena.rdf.model.RDFNode;
import org.apache.jena.rdf.model.Resource;
import org.apache.jena.sparql.core.Var;
import org.apache.jena.sparql.engine.binding.Binding;
import org.apache.jena.sparql.expr.E_Exists;
import org.apache.jena.sparql.expr.E_LogicalAnd;
import org.apache.jena.sparql.expr.E_LogicalOr;
import org.apache.jena.sparql.expr.E_NotEquals;
import org.apache.jena.sparql.expr.E_NotExists;
import org.apache.jena.sparql.expr.E_OneOf;
import org.apache.jena.sparql.expr.E_SameTerm;
import org.apache.jena.sparql.expr.E_Str;
import org.apache.jena.sparql.expr.E_StrStartsWith;
import org.apache.jena.sparql.expr.Expr;
import org.apache.jena.sparql.expr.ExprLib;
import org.apache.jena.sparql.expr.ExprList;
import org.apache.jena.sparql.expr.NodeValue;
import org.apache.jena.sparql.graph.NodeTransform;
import org.apache.jena.sparql.syntax.Element;
import org.apache.jena.sparql.syntax.ElementBind;
import org.apache.jena.sparql.syntax.ElementData;
import org.apache.jena.sparql.syntax.ElementFilter;
import org.apache.jena.sparql.syntax.ElementGroup;
import org.apache.jena.sparql.syntax.ElementNamedGraph;
import org.apache.jena.sparql.syntax.ElementPathBlock;
import org.apache.jena.sparql.syntax.ElementUnion;
import org.apache.jena.sparql.syntax.syntaxtransform.ElementTransform;
import org.apache.jena.sparql.syntax.syntaxtransform.ElementTransformSubst;
import org.apache.jena.sparql.syntax.syntaxtransform.ElementTransformer;
import org.apache.jena.sparql.syntax.syntaxtransform.ExprTransformNodeElement;

/**
 * What an agent may access in a dataspace, as the decision for one document needs it turned around: the
 * <code>(?Rel ?Target)</code> rows the agent's authorizations name, which a document's own rows (its
 * {@link DocumentContext}) have to meet. {@link DocumentContext} fixes the document and asks for the authorizations;
 * this fixes the agent and asks of a graph whether its context meets them, using the same document context query, with
 * <code>$this</code> bound to the graph.
 * <p>
 * A row may carry a condition: a row of the document's own context that has to be there too. The owner's
 * authorizations are the one such case today - they count only on a document whose own graph names the agent as its
 * <code>acl:owner</code>, so they are rows on the condition <code>(acl:owner agent)</code>.
 *
 * @author Martynas Jusevičius {@literal <martynas@atomgraph.com>}
 * @see com.atomgraph.linkeddatahub.vocabulary.LDHC#documentContextQuery
 * @see com.atomgraph.linkeddatahub.vocabulary.LDHC#aclQuery
 */
public class Grants
{

    /**
     * A <code>(?Rel ?Target)</code> row.
     *
     * @param rel the tag: <code>acl:accessTo</code>, <code>acl:default</code>, <code>acl:accessToClass</code> or <code>acl:owner</code>
     * @param target what the tag names
     */
    public record Row(Node rel, Node target) {}

    /** The <code>acl:default</code> tag. */
    private static final Node DEFAULT = NodeFactory.createURI(ACL.NS + "default");

    private final Element context;
    private final String base;
    private final boolean all;
    private final List<Row> rows;
    private final Map<Row, List<Row>> conditional;

    /**
     * Constructs the grants of an agent.
     *
     * @param context the pattern of the document context query
     * @param base the dataspace's base URI, which every graph of the dataspace is under
     * @param all true if the dataspace lets anyone read it, which leaves only the dataspace to check
     * @param rows the rows that hold on any document
     * @param conditional the rows that hold only on a document whose own context has the key row
     */
    public Grants(Element context, String base, boolean all, List<Row> rows, Map<Row, List<Row>> conditional)
    {
        if (context == null) throw new IllegalArgumentException("Context pattern cannot be null");
        if (base == null) throw new IllegalArgumentException("Base URI cannot be null");
        if (rows == null) throw new IllegalArgumentException("Rows cannot be null");
        if (conditional == null) throw new IllegalArgumentException("Conditional rows cannot be null");

        this.context = context;
        this.base = base;
        this.all = all;
        this.rows = Collections.unmodifiableList(new ArrayList<>(rows));
        this.conditional = Collections.unmodifiableMap(new LinkedHashMap<>(conditional));
    }

    /**
     * Returns the grants of an agent from the rows its authorizations name as a non-owner and as an owner: what the
     * owner's add holds on the condition <code>(acl:owner agent)</code>.
     *
     * @param context the pattern of the document context query
     * @param base the dataspace's base URI
     * @param agent agent resource or null
     * @param rows the rows of the agent as a non-owner
     * @param ownerRows the rows of the agent as an owner
     * @return grants
     */
    public static Grants of(Element context, String base, Resource agent, List<Row> rows, List<Row> ownerRows)
    {
        List<Row> ownerOnly = new ArrayList<>(ownerRows);
        ownerOnly.removeAll(rows);
        if (agent == null || ownerOnly.isEmpty()) return new Grants(context, base, false, rows, Map.of());

        return new Grants(context, base, false, rows, Map.of(new Row(ACL.owner.asNode(), agent.asNode()), ownerOnly));
    }

    /**
     * Reads <code>(?Rel ?Target)</code> rows from a result set.
     *
     * @param resultSet result of the grant query
     * @return rows
     */
    public static List<Row> rows(ResultSet resultSet)
    {
        List<Row> rows = new ArrayList<>();
        while (resultSet.hasNext())
        {
            QuerySolution solution = resultSet.next();
            Resource rel = solution.getResource(DocumentContext.REL_VAR_NAME);
            RDFNode target = solution.get(DocumentContext.TARGET_VAR_NAME);
            if (rel != null && target != null) rows.add(new Row(rel.asNode(), target.asNode()));
        }
        return rows;
    }

    /**
     * Returns true if no graph can meet these grants, so that a pattern over any graph has no solutions.
     *
     * @return true if nothing is granted
     */
    public boolean isEmpty()
    {
        return !isAll() && getRows().isEmpty() && getConditional().isEmpty();
    }

    /**
     * Returns the condition a graph has to meet for these grants to reach it.
     * The graph has to be one of the dataspace's: the decision for a document is made by the dataspace its URI belongs
     * to, which the request's origin selects, so one dataspace's authorizations never decide another's graphs where
     * the two share a store. Then its context has to meet an unconditional row, or a conditional one together with
     * the row the condition names. The condition is a separate <code>EXISTS</code>: it binds the graph's context to
     * one row, where the grant rows alone would match every row of it.
     * <p>
     * <b>The <code>acl:accessTo</code> and <code>acl:default</code> rows are read off the graph's URI, not its context.</b>
     * This deliberately breaks the rule that URIs are opaque, as a performance optimisation. The guard is evaluated
     * once per solution of the pattern it guards, not once per graph. The context's <code>acl:default</code> branch
     * walks <code>(sioc:has_parent|sioc:has_container)+</code> through the union graph each time, which made every
     * query over many rows 10-40&times; slower than without access control (13.3 s against 0.56 s for 547k rows of
     * one pattern, measured on a 34M-triple store). String tests on the URI cost about a microsecond a row. They
     * decide exactly what the context would, for every graph the graph store wrote:
     * <ul>
     * <li><code>acl:accessTo</code>: the context names the document itself, so a target matches the graph exactly
     * when it is the graph. Targets outside the dataspace are dropped, since the dataspace test already refuses
     * them.</li>
     * <li><code>acl:default</code>: the context names the document's ancestors. The graph store writes a document
     * only at a URI that ends in a slash and has no empty segment, under the parent <code>resolve("..")</code>
     * names, which has to exist (<code>DocumentHierarchyGraphStoreImpl.put</code>). It also asserts that parent as
     * the document's only containment. So the ancestors are exactly the proper prefixes of the URI that end in a
     * slash, down to the root. The Formal model proves the first half as <code>ancestor_iff</code> (ancestry is the
     * URI-parent chain of a present document); a graph a query reads is present. A target that does not end in a
     * slash is no container, and is left to the context.</li>
     * </ul>
     * Data put into the store without the graph store (a bulk load, say) is not held to this. A graph there that
     * claims no parent, or one other than its URI parent, is read by these tests as the graph store would have
     * written it.
     * <p>
     * The other rows are matched against the context, each row substituted into the branches that can produce it
     * ({@link #match}), so a graph the URI tests refuse does not still walk its ancestors. An agent granted
     * <code>acl:accessTo</code> and <code>acl:default</code> on the root reads every graph of the dataspace, and is
     * left with the dataspace test alone.
     * <p>
     * Every <code>EXISTS</code> holds one branch of the context pattern with the row's constants in it, never one
     * context pattern joined to another. The context pattern reads the graph from <code>$this</code>, which inside
     * <code>EXISTS</code> is a variable of the enclosing query; SPARQL substitutes it, but a store may instead pass the
     * enclosing solution into the pattern, and then only the left side of a join receives it.
     * <p>
     * Every variable of the context query is renamed with a prefix the caller supplies, so that none of them can
     * capture a variable of the query the condition is placed in: an <code>EXISTS</code> sees the bindings around it.
     *
     * @param graph the graph: a variable or an IRI
     * @param prefixes supplies variable prefixes that no variable of the enclosing query starts with
     * @return boolean expression
     */
    public Expr guard(Node graph, Supplier<String> prefixes)
    {
        if (graph == null) throw new IllegalArgumentException("Graph node cannot be null");
        if (prefixes == null) throw new IllegalArgumentException("Prefix supplier cannot be null");

        Expr dataspace = new E_StrStartsWith(new E_Str(ExprLib.nodeToExpr(graph)), NodeValue.makeString(getBase()));
        if (isAll() || coversDataspace(getRows())) return dataspace;

        List<Expr> matches = new ArrayList<>();
        Expr unconditional = rowMatch(graph, prefixes, getRows());
        if (unconditional != null) matches.add(unconditional);
        getConditional().forEach((condition, conditionalRows) ->
        {
            // the rows' cheap URI tests first, so that a graph none of them reaches skips the condition's EXISTS
            Expr conditionalMatch = rowMatch(graph, prefixes, conditionalRows), conditionMatch = match(graph, prefixes, List.of(condition));
            if (conditionalMatch != null && conditionMatch != null) matches.add(new E_LogicalAnd(conditionalMatch, conditionMatch));
        });
        if (matches.isEmpty()) return NodeValue.FALSE;

        return new E_LogicalAnd(dataspace, matches.stream().reduce(E_LogicalOr::new).get());
    }

    /**
     * Returns true if the rows grant every graph of the dataspace: <code>acl:accessTo</code> and
     * <code>acl:default</code> on the root, which are the root itself and every document below it.
     *
     * @param matchRows rows
     * @return true if the rows reach every graph under the base
     */
    protected boolean coversDataspace(List<Row> matchRows)
    {
        Node root = NodeFactory.createURI(getBase());
        return matchRows.contains(new Row(ACL.accessTo.asNode(), root)) && matchRows.contains(new Row(DEFAULT, root));
    }

    /**
     * Returns the expression a graph meets when one of the rows reaches it, or null if none can. The
     * <code>acl:default</code> rows are tested on the URI first, then the <code>acl:accessTo</code> rows, then the
     * rest against the context, with <code>||</code> stopping at the first that holds. See {@link #guard} for why the
     * URI is read.
     *
     * @param graph the graph
     * @param prefixes supplies variable prefixes
     * @param matchRows rows to match
     * @return boolean expression or null
     */
    protected Expr rowMatch(Node graph, Supplier<String> prefixes, List<Row> matchRows)
    {
        List<Expr> alternatives = new ArrayList<>();
        ExprList accessTo = new ExprList();
        List<Row> rest = new ArrayList<>();
        Expr graphStr = new E_Str(ExprLib.nodeToExpr(graph));

        for (Row row : matchRows)
        {
            boolean inDataspace = row.target().isURI() && row.target().getURI().startsWith(getBase());
            if (row.rel().equals(ACL.accessTo.asNode()) && row.target().isURI())
            {
                if (inDataspace) accessTo.add(NodeValue.makeNode(row.target()));
            }
            else if (row.rel().equals(DEFAULT) && row.target().isURI() && row.target().getURI().endsWith("/"))
            {
                // strictly below the container: a proper prefix of the graph's URI. Not the container itself, which
                // acl:default does not reach
                if (inDataspace) alternatives.add(new E_LogicalAnd(
                    new E_StrStartsWith(graphStr, NodeValue.makeString(row.target().getURI())),
                    new E_NotEquals(graphStr, NodeValue.makeString(row.target().getURI()))));
            }
            else rest.add(row);
        }

        if (!accessTo.isEmpty()) alternatives.add(new E_OneOf(ExprLib.nodeToExpr(graph), accessTo));
        if (!rest.isEmpty())
        {
            Expr restMatch = match(graph, prefixes, rest);
            if (restMatch != null) alternatives.add(restMatch);
        }
        if (alternatives.isEmpty()) return null;

        return alternatives.stream().reduce(E_LogicalOr::new).get();
    }

    /**
     * Returns the expression a graph meets when its context has one of the rows, or null if no branch of the context
     * can produce any of them.
     * <p>
     * When the context is a union of groups, as the document context query is, each row is substituted into each
     * branch that can produce it: the branch's <code>BIND</code> of the tag is dropped, <code>?Rel</code> and
     * <code>?Target</code> become the row's constants, and a <code>BIND</code> of <code>?Target</code> to an
     * expression becomes a filter that the expression is the row's target. One <code>EXISTS</code> per row and branch,
     * joined with <code>||</code>, finds the same rows as the context joined to a <code>VALUES</code> table of them,
     * and costs far less per graph: Jena evaluates that join as the table substituted into the whole union, its
     * <code>BIND</code>s re-evaluated on every row - 16 s against 2.8 s for 100k rows of a three-way join, measured
     * on a 34M-triple store. A branch whose tag is a constant no row carries is never evaluated, so a graph the URI
     * tests of {@link #rowMatch} refuse does not walk its ancestors after all.
     * <p>
     * A branch that requires the graph to have no triples ({@link #requiresEmpty}) is left out: it is there for an
     * uploaded file, which has no graph of its own, and the guard only tests a graph the query has just read a triple
     * from, so the branch cannot hold. Leaving it out cannot grant more, only less, and only on a graph with no triples
     * to read. Kept, it looked its document's type up in every graph of the store (<code>GRAPH ?g</code>) for each
     * solution the URI tests refuse: 12.8 s against 0.82 s for 20k rows, measured on a 34M-triple store.
     * <p>
     * A context of any other shape is joined to the rows as a <code>VALUES</code> table, as a whole.
     *
     * @param graph the graph
     * @param prefixes supplies variable prefixes
     * @param matchRows rows to match
     * @return boolean expression or null
     */
    protected Expr match(Node graph, Supplier<String> prefixes, List<Row> matchRows)
    {
        List<ElementGroup> branches = branches(getContext());
        if (branches == null) return new E_Exists(joined(graph, prefixes.get(), matchRows));

        List<Expr> exists = new ArrayList<>();
        for (Row row : matchRows)
            for (ElementGroup branch : branches)
            {
                if (requiresEmpty(branch)) continue;
                ElementGroup instance = instantiate(branch, row);
                if (instance != null) exists.add(new E_Exists(rename(instance, graph, prefixes.get())));
            }
        if (exists.isEmpty()) return null;

        return exists.stream().reduce(E_LogicalOr::new).get();
    }

    /**
     * Returns the context of the graph joined with the given rows as a <code>VALUES</code> table: a match is a row of
     * both.
     *
     * @param graph the graph
     * @param prefix the prefix of the context query's variables
     * @param matchRows rows to match
     * @return graph pattern
     */
    protected Element joined(Node graph, String prefix, List<Row> matchRows)
    {
        Var rel = Var.alloc(prefix + DocumentContext.REL_VAR_NAME), target = Var.alloc(prefix + DocumentContext.TARGET_VAR_NAME);
        ElementData data = new ElementData(List.of(rel, target), matchRows.stream().
            map(row -> Binding.builder().add(rel, row.rel()).add(target, row.target()).build()).
            toList());

        ElementGroup group = new ElementGroup();
        group.addElement(rename(getContext(), graph, prefix));
        group.addElement(data);
        return group;
    }

    /**
     * Returns a pattern of the context query with <code>$this</code> replaced by the graph and every other variable
     * renamed with the prefix, so that none can capture a variable of the query around it.
     *
     * @param element pattern
     * @param graph the graph
     * @param prefix variable prefix
     * @return pattern
     */
    protected static Element rename(Element element, Node graph, String prefix)
    {
        NodeTransform rename = node ->
        {
            if (!node.isVariable()) return node;
            if (node.getName().equals(SPIN.THIS_VAR_NAME)) return graph;
            return Var.alloc(prefix + node.getName());
        };
        ElementTransform transform = new ElementTransformSubst(rename);
        return ElementTransformer.transform(element, transform, new ExprTransformNodeElement(rename, transform));
    }

    /**
     * Returns the branches of a context that is a union of groups, or null for a context of any other shape.
     *
     * @param context context pattern
     * @return branches or null
     */
    protected static List<ElementGroup> branches(Element context)
    {
        if (!(context instanceof ElementGroup group) || group.size() != 1 || !(group.get(0) instanceof ElementUnion union)) return null;
        if (!union.getElements().stream().allMatch(ElementGroup.class::isInstance)) return null;

        return union.getElements().stream().map(ElementGroup.class::cast).toList();
    }

    /**
     * Returns true if a branch of the context requires the graph to have no triples: it has
     * <code>FILTER NOT EXISTS { GRAPH $this { ?s ?p ?o } }</code>.
     *
     * @param branch context branch
     * @return true if the branch holds only of a graph with no triples
     */
    protected static boolean requiresEmpty(ElementGroup branch)
    {
        return branch.getElements().stream().anyMatch(element ->
            element instanceof ElementFilter filter && filter.getExpr() instanceof E_NotExists notExists &&
                unwrap(notExists.getElement()) instanceof ElementNamedGraph named &&
                named.getGraphNameNode().isVariable() && named.getGraphNameNode().getName().equals(SPIN.THIS_VAR_NAME) &&
                unwrap(named.getElement()) instanceof ElementPathBlock block && block.getPattern().size() == 1 &&
                block.getPattern().get(0).isTriple() && matchesAny(block.getPattern().get(0).asTriple()));
    }

    /**
     * Returns true if a triple pattern matches every triple: three distinct variables.
     *
     * @param triple triple pattern
     * @return true if the pattern matches any triple
     */
    protected static boolean matchesAny(Triple triple)
    {
        return triple.getSubject().isVariable() && triple.getPredicate().isVariable() && triple.getObject().isVariable() &&
            Set.of(triple.getSubject(), triple.getPredicate(), triple.getObject()).size() == 3;
    }

    /**
     * Returns the element a group of one element holds, or the element itself.
     *
     * @param element element
     * @return the innermost element
     */
    protected static Element unwrap(Element element)
    {
        while (element instanceof ElementGroup group && group.size() == 1) element = group.get(0);
        return element;
    }

    /**
     * Returns a branch of the context with a row substituted into it, or null if the branch cannot produce the row:
     * it binds <code>?Rel</code> or <code>?Target</code> to a different constant.
     *
     * @param branch context branch
     * @param row grant row
     * @return the branch with the row's constants in place of <code>?Rel</code> and <code>?Target</code>, or null
     */
    protected static ElementGroup instantiate(ElementGroup branch, Row row)
    {
        Map<String, Node> values = Map.of(DocumentContext.REL_VAR_NAME, row.rel(), DocumentContext.TARGET_VAR_NAME, row.target());
        ElementGroup group = new ElementGroup();
        for (Element element : branch.getElements())
        {
            if (element instanceof ElementBind bind && values.containsKey(bind.getVar().getName()))
            {
                Node value = values.get(bind.getVar().getName());
                if (bind.getExpr().isConstant())
                {
                    if (!bind.getExpr().getConstant().asNode().equals(value)) return null;
                }
                else group.addElement(new ElementFilter(new E_SameTerm(bind.getExpr(), NodeValue.makeNode(value))));
            }
            else group.addElement(element);
        }

        NodeTransform substitute = node -> node.isVariable() && values.containsKey(node.getName()) ? values.get(node.getName()) : node;
        ElementTransform transform = new ElementTransformSubst(substitute);
        return (ElementGroup)ElementTransformer.transform(group, transform, new ExprTransformNodeElement(substitute, transform));
    }

    /**
     * Returns the pattern of the document context query.
     *
     * @return graph pattern
     */
    public Element getContext()
    {
        return context;
    }

    /**
     * Returns the base URI of the dataspace.
     *
     * @return base URI
     */
    public String getBase()
    {
        return base;
    }

    /**
     * Returns true if the dataspace lets anyone read it.
     *
     * @return true for a dataspace read without authorization
     */
    public boolean isAll()
    {
        return all;
    }

    /**
     * Returns the rows that hold on any document.
     *
     * @return rows
     */
    public List<Row> getRows()
    {
        return rows;
    }

    /**
     * Returns the rows that hold only on a document whose own context has the key row.
     *
     * @return rows by condition
     */
    public Map<Row, List<Row>> getConditional()
    {
        return conditional;
    }

}
