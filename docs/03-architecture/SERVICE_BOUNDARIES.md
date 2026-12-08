# Service ownership
| Service | Owns |
|---|---|
| platform | tenants, subscriptions, entitlements |
| identity | memberships, roles, permissions |
| institution | branches, facilities, settings |
| admission | enquiries, applications, saga |
| student | identity, guardians, enrollment, alumni |
| academic | curriculum, capacity, lessons, assignments, timetable |
| attendance | attendance sessions and records |
| examination | assessments, question bank, results, certificates |
| finance | fee demands, ledger, receipts, refunds, scholarships |
| hr | employees, leave, payroll |
| campus | library, transport, hostel, assets, visitors, health |
| engagement | events, PTA, activities, tasks |
| notification | delivery and preferences |
| document | file metadata, rendering |
| reporting | read projections and exports |
| audit | audit projections and access records |
Gateway owns routing and rate limiting, not domain data. Services exchange stable IDs and versioned contracts. Campus subdomains have separate internal ownership boundaries; split deployment only when justified.
