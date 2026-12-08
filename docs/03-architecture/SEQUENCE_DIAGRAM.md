# Enrollment sequence
```mermaid
sequenceDiagram
 participant A as Admission
 participant C as Academic
 participant S as Student
 participant F as Finance
 A->>C: Reserve seat with idempotency key
 C-->>A: Reservation ID
 A->>S: Create or link and enroll
 S-->>A: Enrollment ID
 A->>C: Commit reservation
 A->>F: Initialize fee obligations
 F-->>A: Fee account ready
 A->>A: Mark completed
```
Every command has durable retry state; pre-enrollment terminal failure releases seat; post-enrollment failures require forward recovery or authorized compensation.
