# Load report

How many users the API holds at once, on the school PC used for the defense.

## Server

Measured on: 06/11/2026 (school PC z1r3p2), measured again on 11/12/2026 (school PC z1r1p1, same model) after the
per-user rate limits.

|        |                                                                                         |
|--------|-----------------------------------------------------------------------------------------|
| CPU    | Intel Core i7-14700, 20 cores (8 performance + 12 efficient), 28 threads, up to 5.4 GHz |
| RAM    | 15 GiB (about 9 GiB available before the test), 4 GiB swap                              |
| Disk   | 18 GB home partition, 6.8 GB free                                                       |
| OS     | Ubuntu 22.04.5 LTS, kernel 6.8.0-138-generic (6.8.0-149 on 11/12)                       |
| Docker | 29.7.2; on 11/12 the api and db containers are capped at 1 GiB (`infra/compose.prod.yml`) |

The API, MariaDB, Redis and k6 all run on this one machine (`make prod`, then `make load`), so k6 takes part of the CPU:
the real limit is a little higher than measured.

## Method

- `make load s=<scenario> vus=<n>`: `load-seed.js` creates `n` users, 10 public rooms with 5 tracks each and access
  tokens, then k6 runs the scenario.
- Ramp up 30 s, hold 1 min, ramp down 10 s.
- A step passes if p95 < 500 ms and errors < 1 %, the limits from Technical Requirements. We raise `vus` until a step
  fails.

### Scenarios

- `connect`: each user opens a Socket.IO connection, subscribes to its room and stays connected. Measures how many
  listeners the server holds.
- `vote`: each user votes for every track of its room, then removes and puts back one vote every 2.5 s, under the API
  limit of 60 vote calls per user per minute (`backend/src/security/limits.js`). At the end, each track must count
  exactly one vote per user of its room (`vote_mismatches` = 0): no vote lost, none doubled.

The scripts parse `.data.json` once, inside the `SharedArray` callbacks. Before 11/12 every VU parsed its own copy
(2 MB at 1600 users), and k6 itself ran out of memory around 3,000 VUs: that, not the API, was the 5000 VUs limit of
the first `connect` run.

## Results

### connect (11/12/2026)

| VUs   | connect p95 | ack p95 | errors | verdict                                                    |
|-------|-------------|---------|--------|------------------------------------------------------------|
| 5000  | 7 ms        | 3 ms    | 0.00%  | ok                                                         |
| 7500  | 11 ms       | 3 ms    | 0.00%  | ok (api 71 % CPU, 375 MiB)                                 |
| 10000 | 3.89 s      | 48 ms   | 49.8%  | fail: k6 at ~1950 % CPU saturates the machine, api at 29 % |

On 06/11 (k6 still parsing the data per VU): 400, 800 and 1600 VUs ok with p95 2-3 ms; 5000 killed k6 (out of memory).

### vote (11/12/2026, 2.5 s pause, under the vote limit)

| VUs  | vote p95  | errors | votes sent | vote_mismatches | verdict          |
|------|-----------|--------|------------|-----------------|------------------|
| 400  | 17.31 ms  | 0.00%  | 14922      | 0               | ok               |
| 1600 | 89.99 ms  | 0.00%  | 59074      | 0               | ok               |
| 3200 | 170.72 ms | 0.00%  | 116675     | 0               | ok               |
| 4000 | 316.3 ms  | 0.00%  | 138268     | 0               | ok               |
| 4500 | 515.68 ms | 0.00%  | 143082     | 0               | fail (p95>500ms) |
| 5000 | 905.58 ms | 0.00%  | 140312     | 0               | fail (p95>500ms) |
| 7000 | 1.8 s     | 0.00%  | 152832     | 0               | fail (p95>500ms) |

On 06/11 the scenario voted as fast as the API answered (no pause, no vote limit yet): 1600 VUs ok at p95 485 ms,
1800 failed. Each of those users sent ~30 votes/s, far more than a real user can.

## Final figure

The API holds **4000 users voting at the same time** (each at the pace the vote limit allows) with p95 = 316 ms, zero
errors and no vote lost or doubled.

The API holds **7500 users connected at the same time** with p95 = 11 ms and zero errors. Past that, the load generator
running on the same machine is the limit, not the API.

## Bottleneck

### Vote scenario

On 11/12, past 4000 VUs, the API process is at ~140-155 % CPU (Node runs our code on one thread) and MariaDB at
~90-95 %; Redis stays under 10 % and memory under 400 MiB. Throughput levels off at ~1,350-1,500 votes/s (~2,800
requests/s): extra users only wait in line, so p95 grows with the VU count. (06/11, no pause: flat ~1,870 votes/s,
the API saturated from 50 VUs on.) Even
past the limit (1800 VUs) `vote_mismatches` stays 0: no vote is lost or doubled under saturation. Next step to go
further: several API instances (Node cluster or containers behind a proxy). State lives in MariaDB and Redis and
Socket.IO uses the Redis adapter, so nothing blocks it.

### Connect Scenario

The connect scenario is far lighter for the containers: at 7500 listeners the API uses 71 % CPU and 375 MiB. At 10000,
k6 takes ~1950 % CPU on the same 28-thread machine and half the connections fail while the API sits at 29 %: the limit
is the load generator. Measuring further needs k6 on another machine.

## Limits of this test

- One machine for everything: no network latency between the phone and the server.
- Users never log in during the test (argon2 would dominate the measure); login is limited by its rate limit anyway.
- No scenario measures the `room.changed` fan-out under load: `vote` opens no socket, and `connect` listeners receive no
  event.
- VUs vote without pause: 1600 VUs send ~3,750 requests/s. A real user votes every few seconds, so 1600 VUs stand for
  far more than 1600 people.
- Control Delegation is not load tested: few actors per room, commands limited to 120/min per user, concurrent skips
  covered by integration tests.
