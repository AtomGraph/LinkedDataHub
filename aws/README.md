# LinkedDataHub AWS extension

An extension of [LinkedDataHub](https://github.com/AtomGraph/LinkedDataHub) that lets it use an [Amazon Neptune](https://aws.amazon.com/neptune/) cluster with IAM authentication as its triplestore. Every request the platform sends to the cluster (SPARQL queries and updates, Graph Store Protocol reads and writes) is signed with [AWS Signature Version 4](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_sigv.html).

It is a jar in the platform image, which finds it through `ServiceLoader`: it is the platform's `ServiceExtension` for Neptune. It brings the `aws:NeptuneService` class (a subclass of `sd:Service`), the Java implementation such a description is wrapped in (`NeptuneService`, so the platform takes it wherever it takes a service), and the request signing of its clients.

## Enabling

It is off unless `ENABLE_AWS=true`, which `LinkedDataHubAWSStack` sets and this repository's image does not. On, it:

- recognizes `aws:NeptuneService` descriptions as services and signs their requests;
- seeds the namespace ontology of a new dataspace with `owl:imports <https://w3id.org/atomgraph/linkeddatahub/aws#>`, so Neptune services can be created in the UI. A dataspace that existed before gets the class by adding that import to its namespace ontology.

## Configuration

A dataspace's store, in `system.trig`:

```turtle
@prefix aws: <https://w3id.org/atomgraph/linkeddatahub/aws#> .

<urn:linkeddatahub:services/end-user> a aws:NeptuneService ;
    sd:endpoint <https://db.cluster-xxxx.eu-west-1.neptune.amazonaws.com:8182/sparql> ;
    a:graphStore <https://db.cluster-xxxx.eu-west-1.neptune.amazonaws.com:8182/sparql/gsp/> ;
    aws:region "eu-west-1" .
```

- **Credentials** are those of the environment, resolved by the AWS SDK's default chain: the ECS task role, the EC2 instance profile, or the `AWS_ACCESS_KEY_ID`/`AWS_SECRET_ACCESS_KEY`/`AWS_SESSION_TOKEN` variables. They are resolved for each request, so temporary credentials are refreshed. The role needs `neptune-db:*` (or narrower) on the cluster. EKS web identity (IRSA) would also need the SDK's `sts` module on the classpath; it is not included.
- **Region** is the service's `aws:region`, or the environment's (`AWS_REGION`, the instance metadata) when the service names none.
- A request that cannot be signed (no credentials, no region) fails and does not go out unsigned.

## Querying a cluster from a dataspace

A cluster that is not a dataspace's store is queried from blocks like any other SPARQL service: a Neptune service created in the UI (or a Generic Service) names its endpoint, and the queries go through the platform's Linked Data proxy. The proxy signs them only for an endpoint the deployment declares in `system.trig`, beside the dataspaces' stores and named by no `lds:service`:

```turtle
<urn:linkeddatahub:services/neptune>
{
    <urn:linkeddatahub:services/neptune> a aws:NeptuneService ;
        dct:title "Neptune" ;
        sd:endpoint <https://db.cluster-xxxx.eu-west-1.neptune.amazonaws.com:8182/sparql> ;
        aws:region "eu-west-1" .
}
```

For that endpoint the proxy:

- signs the request with the extension, and sends no client certificate or delegation;
- skips the private-address check, since the deployment chose the address (a cluster inside the VPC is on one); a redirect elsewhere is checked as usual;
- forwards only queries (`GET`, `HEAD`, `POST`), and only for an agent who may query the dataspace's own endpoint: anyone on a public dataspace, otherwise `acl:Read` (`GET`, `HEAD`) or `acl:Append` (`POST`) on `{base}sparql`, which the seeded authorization grants every authenticated agent;
- works whether or not the Linked Data proxy is enabled for other targets.

A description in a dataspace's documents never makes the proxy sign: any writer could make one name any endpoint. Keep the IAM role to the read actions (`neptune-db:ReadDataViaQuery`) on the clusters you declare.

## Build

The Dockerfile builds it after the platform and puts `linkeddatahub-aws.jar` and the AWS SDK jars (`target/lib/`) into the webapp. To build it on its own, install the platform first, which puts the `-classes` jar this module compiles against into the local Maven repository:

```bash
mvn install            # at the repository root
cd aws && mvn verify
```

Its version is the platform's (`make cli-version` and `release.sh` keep it in step), since it resolves the platform's classes by `${project.version}`.

## Tests

`mvn verify` runs the unit tests, as does the image build:

- `SigV4SignerTest`: the signer against a verifier written from the SigV4 specification, which is itself checked against AWS's published test suite signatures.
- `NeptuneServiceExtensionTest`: a description typed `aws:NeptuneService` alone is a `NeptuneService`; which services get signed, and in which region; off unless enabled; that `ServiceLoader` finds the extension.
- `NeptuneServiceContextTest`: the platform's own clients of a Neptune service typed `aws:NeptuneService` alone, built as the platform builds them (Jersey with the Apache connector, buffered entities), against a local server that checks each request's signature as AWS does: queries, updates, Graph Store `PUT`/`POST`/`HEAD`/`DELETE`, the quad store, a request without credentials, and an unsigned control.

None of them reaches AWS: a test against a real Neptune cluster is still to be written.
