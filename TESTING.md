# Testing and trade-offs

## Observed results

| Test | Result |
| --- | --- |
| Two real SIM calls in Hinglish, same contact, USB backend | Friday 11 AM changed to Tuesday 4 PM. One follow-up showed the old and new times. Both calls stayed in history. |
| Local server offline during both calls | After the server restarted, Live Sync processed both pending recordings and Android posted two notifications. |
| Two synthetic recordings with different voices | The app grouped the report update and kept the taxi task separate. Selecting Speaker 1 moved the report to My tasks. |
| Paired cloud request, synthetic MP3, USB forwarding removed | Android saved the Monday 4 PM correction and posted a notification. The cable was still connected for debugging. |
| Access checks | The cloud endpoint rejected missing authorization. A valid token with invalid audio reached the MP3 validation check. |

These are individual test cases. A real SIM call through the disconnected cloud path and independent user feedback still need separate verification.

## What broke

1. Google Phone exposed recordings in call history but I could not find them in shared storage. ODialer exposed both voices as MP3 files. This limits device compatibility.
2. On the first SIM test, Android detected the new file but processing waited until the app came to the foreground. I added a visible, time-limited sync session with retries.
3. The model assigned an anonymous promise to the other person. Tasks now start in Review. The user can identify their speaker label or assign an individual task.
4. The model sometimes lost the hour or flagged an explicit PM as uncertain. The server checks quoted time expressions. Ambiguous times still need confirmation.
5. Python 3.13 loaded a dependency built for 3.12. A dedicated 3.12 virtual environment fixed startup.

## Scope

I used the existing recorder so I could spend time on changed deadlines. I left out voice enrolment, per-recording upload approval, long recording compression and iOS. The current cloud prototype pairs one device. It is not a multi-user service.
