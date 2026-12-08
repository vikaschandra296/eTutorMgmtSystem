# Components
```mermaid
flowchart TD
 UI[React PWA] --> Edge[WAF and ALB]
 Edge --> GW[Gateway / BFF]
 GW --> ID[OIDC]
 GW --> S[Domain services]
 S --> DB[(Service-owned PostgreSQL)]
 S --> K[Kafka outbox relay]
 K --> R[Reporting and notification]
 S --> C[(Redis)]
 S --> O[(Private S3)]
```
