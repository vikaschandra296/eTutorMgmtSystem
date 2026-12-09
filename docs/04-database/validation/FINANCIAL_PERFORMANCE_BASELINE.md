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
