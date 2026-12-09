# Financial performance baseline
Workflow 208: https://github.com/vikaschandra296/eTutorMgmtSystem/actions/runs/48358017289
Both versions passed 565 distinct regression IDs.
| PG | Payments | Samples | P50 ms | P95 ms | Max ms |
|---|---:|---:|---:|---:|---:|
|16|102|30|0.671|0.853|2.259|
|16|502|30|2.752|2.810|3.385|
|16|1002|30|5.985|7.337|7.700|
|18|102|30|0.398|0.547|1.581|
|18|502|30|1.620|1.686|2.263|
|18|1002|30|3.468|3.605|4.045|
Single transaction, synthetic payments, one allocation, no commit/network/concurrent contention. CI hardware varies. Not production capacity evidence. Next: inspect representative aggregate plans, expand populated allocation/refund/demand fixtures, compare targeted indexes on identical datasets and retain full correctness gates. Tenant-wide scans and serialization remain potential scaling limits even with indexes. No production SLA acceptance.

## Verified index comparison and workload evidence (2026-12-09)
Historical index comparison: [run 219](https://github.com/vikaschandra296/eTutorMgmtSystem/actions/runs/48363024245). Refund-only index reduced P95 from 53.455 to 3.494 ms (PG16) and 39.459 to 3.130 ms (PG18), on 1001 allocations and 1000 refunds. V036 installs the eligible refund partial index; [run 224](https://github.com/vikaschandra296/eTutorMgmtSystem/actions/runs/48364044753) passed both versions. Allocation and scholarship candidate indexes remain deferred.

Expanded JDBC workload: [run 228](https://github.com/vikaschandra296/eTutorMgmtSystem/actions/runs/48366280411), commit 655cdc89b5f4d24eca18a00dc153c9b0f6ffcdb4. Both jobs passed 36 migrations, 565 distinct regression IDs and 11 JUnit tests each. Each scenario committed 300 transactions per database (20/40/80/160 at 1/2/4/8 workers), 1800 total. Final allocation balances returned to 800.

| PG | Scenario | Workers | P50 ms | P95 ms | TPS |
|---|---|---:|---:|---:|---:|
|16|hot_row|1|1.459|2.685|455.549|
|16|hot_row|2|3.671|8.499|462.072|
|16|hot_row|4|3.910|12.366|788.263|
|16|hot_row|8|5.797|25.056|877.412|
|16|same_tenant|1|0.894|1.484|779.690|
|16|same_tenant|2|1.305|4.936|994.047|
|16|same_tenant|4|2.097|10.759|1006.581|
|16|same_tenant|8|3.993|38.025|841.479|
|16|different_tenants|1|0.853|1.425|857.731|
|16|different_tenants|2|0.877|2.178|1462.627|
|16|different_tenants|4|1.757|9.454|1316.789|
|16|different_tenants|8|2.879|10.850|1838.260|
|18|hot_row|1|1.560|3.084|381.191|
|18|hot_row|2|3.464|9.656|428.405|
|18|hot_row|4|4.819|17.775|560.475|
|18|hot_row|8|7.077|30.121|712.786|
|18|same_tenant|1|1.368|1.822|592.130|
|18|same_tenant|2|2.173|6.261|716.752|
|18|same_tenant|4|3.565|13.858|687.529|
|18|same_tenant|8|4.389|28.018|822.872|
|18|different_tenants|1|1.065|1.871|674.013|
|18|different_tenants|2|1.733|2.283|976.790|
|18|different_tenants|4|1.986|4.738|1489.909|
|18|different_tenants|8|3.947|11.362|1422.016|

Decision: retain tenant-wide serialization for pilot pending sustained restricted-role measurements. These short synthetic privileged-connection tests have unequal per-tenant fixture sizes and do not isolate lock cost from aggregate scan cost. Separate CI runners preclude reliable version ranking. No production capacity or SLA claim. Outstanding: sustained representative workloads, restricted runtime roles, V036 catalog/deployment checks and managed PostgreSQL privileges.
