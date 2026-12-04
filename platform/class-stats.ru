# Counts the store's instances per class into its statistics graph, as VoID class partitions, replacing what was there.
# The platform keeps the counts current as documents are written (ClassStatistics.java) and the dataspace's
# /.well-known/void serves them; this full count is what they start from, and what repairs a write that went past the
# platform. It runs after seeding (entrypoint.sh) and before the triplestore starts (class-stats.sh, straight on the TDB2
# files), so a count over a large store is held to no query timeout.
# Partition IRIs are the statistics graph's IRI with the class's URI encoded as the fragment, the same ones the
# platform's updates address. COUNT(?s) rather than COUNT(DISTINCT ?s): a counter per class instead of a set of every
# subject, which on a large store can exhaust the heap; a resource typed in several graphs counts once per graph, as the
# platform's updates count it. Only IRI classes, which an update can name.
PREFIX void: <http://rdfs.org/ns/void#>

DROP SILENT GRAPH <urn:linkeddatahub:statistics> ;

INSERT
  { GRAPH <urn:linkeddatahub:statistics>
      { <urn:linkeddatahub:statistics> a void:Dataset ;
          void:classPartition ?partition .
        ?partition void:class ?type ;
          void:entities ?count .
      }
  }
WHERE
  { { SELECT ?type (COUNT(?s) AS ?count)
      WHERE
        { GRAPH ?g
            { ?s  a  ?type }
          FILTER ( ( ?g != <urn:linkeddatahub:statistics> ) && isIRI(?type) )
        }
      GROUP BY ?type
    }
    BIND (IRI(CONCAT("urn:linkeddatahub:statistics#", ENCODE_FOR_URI(STR(?type)))) AS ?partition)
  }
