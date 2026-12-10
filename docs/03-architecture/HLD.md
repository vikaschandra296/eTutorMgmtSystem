# High-level design
Status: architecture baseline, not implemented.
React/TypeScript PWA -> CloudFront/WAF -> gateway -> Java 21 Spring Boot domain services. OIDC via Keycloak; gateway and each resource server validate issuer, audience and expiry. Tenant and branch membership are resolved server-side. PostgreSQL 16 service-owned schemas, Kafka outbox, Redis cache, S3 private objects. ECS Fargate pilot; EKS only after measured need.
Targets: 99.9% monthly availability, proposed API p95 300ms for standard reads under defined load (supersedes earlier 500ms draft target; workload and acceptance criteria pending), 100k students, 2k concurrent users, RPO 15min, RTO 60min. All unverified.
No cross-service database joins. Reporting consumes authorized projections. Finance is authoritative for posted balances. Student service owns enrollment. Academic service owns capacity and scheduling. Health records require distinct permissions.
