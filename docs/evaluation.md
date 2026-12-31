# Evaluate face recognition and liveness detection

[Start the Docker server](https://docs.identixia.com/facesdk/deployment/docker) · [Explore face API examples](https://docs.identixia.com/facesdk/index-reference) · [Find a platform sample](https://github.com/identixia-IDV/identixia-face-samples#where-should-i-start)

Use this worksheet to compare runs of Identixia FaceSDK on the devices you intend to support. Start with the [platform samples](https://docs.identixia.com/facesdk/products) and an active evaluation license. Use consenting testers and synthetic case IDs. Keep raw images and biometric templates out of shared reports.

## Set up a repeatable test

1. Choose one edition. Full runs both workflows. Recognition compares faces. Liveness checks the presentation.
2. Record the SDK version, device, OS, camera, method, threshold and lighting. Keep them fixed for the first round.
3. Run **Face Detection** with a clear portrait, then a blank wall. Confirm one detected face and zero faces respectively. If the camera fails or the license is inactive, fix setup before scoring a test.
4. Measure the first run separately, then repeat with the engine loaded. Change only one condition between rounds, such as the lighting or camera distance.

## Record your results

Copy these rows for each test condition. Skip operations outside your edition. Enter the actual score, decision, elapsed time and any error code.

| Case | Input | Expected result | Actual result | Time (ms) |
| --- | --- | --- | --- | --- |
| D1 | Clear portrait | One face | | |
| D2 | Blank wall | Zero faces | | |
| V1 | Two different photos of the same person | Match | | |
| V2 | Two different people | No match | | |
| L1 | Live camera capture | Live | | |
| L2 | Printed portrait presented to camera | Rejected | | |
| L3 | Follow the active challenge | Completed and accepted | | |
| L4 | Leave the challenge incomplete | No successful result | | |

## Interpret the outcome

- **Verification** — Compare scores for matching and different people at the same threshold. Count accepted mismatches and rejected genuine pairs separately. A similarity score is not a probability of identity.
- **Liveness** — Count rejected live attempts and accepted presentations separately. Track camera failures, timeouts and unusable captures in their own column or notes.
- **Performance** — Measure from the same start and end points every time. Compare cold start and repeated runs separately. For a service, distinguish network time from inference time.
- **Next decision** — If the sample runs, test representative devices and conditions against criteria agreed before the trial. A small demonstration cannot establish an accuracy rate or prove resistance to every attack.

[Capture guidelines](https://docs.identixia.com/facesdk/api/capture) · [API examples](https://docs.identixia.com/facesdk/api/index) · [Troubleshooting](https://docs.identixia.com/facesdk/faq)
