# Enrollment sequence
```mermaid
sequenceDiagram
 participant A as Admission
 participant C as Academic
 participant S as Student
 participant F as Finance
 A->>C: Reserve seat with idempotency key
 C-->>A: Reservation ID
 A->>C: Atomically convert unexpired hold to allocation
 C-->>A: Durable allocation ID
 A->>S: Idempotent enrollment against allocation
 S-->>A: Enrollment ID
 A->>F: Initialize fee obligations
 F-->>A: Fee account ready
 A->>A: Mark completed
```
Every command has durable retry state; before allocation, terminal failure releases hold; after allocation, retry forward or compensate only after verifying enrollment outcome. Shared database deployment converts hold and inserts enrollment atomically.
