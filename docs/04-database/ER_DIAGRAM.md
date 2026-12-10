# Foundation ER diagram
```mermaid
erDiagram
 TENANT ||--o{ BRANCH : owns
 TENANT ||--o{ MEMBERSHIP : owns
 MEMBERSHIP ||--o{ BRANCH_GRANT : receives
 BRANCH ||--o{ BRANCH_GRANT : scopes
 TENANT ||--o{ ROLE : defines
 ROLE ||--o{ ROLE_PERMISSION : contains
 MEMBERSHIP ||--o{ MEMBERSHIP_ROLE : receives
 ROLE ||--o{ MEMBERSHIP_ROLE : assigned
 TENANT ||--o{ ENTITLEMENT : enables
 TENANT ||--o{ OUTBOX : emits
 TENANT ||--o{ AUDIT : records
```
Logical relationships across schemas; production service boundaries require contracts rather than cross-database foreign keys.
