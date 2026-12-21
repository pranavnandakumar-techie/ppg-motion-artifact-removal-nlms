# Motion Artifact Removal from Wrist PPG using NLMS Adaptive Filtering

Heart rate and rough SpO₂ from a MAX30102 PPG sensor during motion, using a Normalized LMS (NLMS) adaptive filter that takes an accelerometer as its noise reference.

Course project for **Digital Signal Processing Practice**, IIITDM Kancheepuram.

---

## The problem

A PPG sensor shines light into the skin and measures how much comes back. Each heartbeat changes the blood volume under the sensor, so the returned light pulses slightly. When the arm moves, the sensor shifts on the skin and the returned light changes far more than the pulse does. The motion artifact is as large as the heartbeat and sits in the same frequency band, so a normal band-pass filter cannot separate them.

## The idea

The accelerometer feels the motion but not the pulse. If we can learn how the motion shows up in the PPG, we can predict that part from the accelerometer and subtract it. What is left is the pulse.

```
PPG  =  pulse  +  motion artifact
ACC  =  motion only
              │
   NLMS learns: motion artifact ≈ w · ACC
              │
   cleaned PPG  e(n) = PPG(n) − w · ACC(n)   →  this is the pulse
```

The project has two stages:

1. Validate the method on the **PhysioNet wrist-PPG exercise dataset**.
2. Repeat it on our own **ESP32 hardware**.

---

## System overview

```
MAX30102 (red + IR) ─┐
                     ├─► ESP32 ─► USB serial ─► MATLAB capture ─► recordingN.csv
Motion sensor (x,y,z)┘   100 Hz   115200 baud

recordingN.csv ─► band-pass 0.5–8 Hz ─► NLMS filter ─► cleaned PPG
                                                          ├─► heart rate (FFT windows + tracker)
                                                          ├─► beat peaks (band-pass + findpeaks)
                                                          └─► SpO₂ (rough, red/IR AC–DC ratio)
```

### Hardware

| Part | Details |
|---|---|
| Microcontroller | ESP32 (I²C on GPIO 21 = SDA, GPIO 22 = SCL) |
| PPG sensor | MAX30102, I²C address 0x57, red + IR LEDs, 100 Hz, via the SparkFun `MAX30105` library |
| Motion sensor | MPU-6050-family accelerometer, I²C address 0x68, ±4 g range, output in m/s² |
| Link to PC | USB serial, 115200 baud |

### Recorded CSV format

One line per sample, with this header:

```
n, t_us, red, ir, x, y, z
```

`n` is the sample counter, `t_us` is the ESP32 timestamp in microseconds, `red` and `ir` are raw ADC counts, and `x, y, z` are acceleration in m/s².

---

## Method

All processing is in MATLAB. The steps follow the order of the pipeline.

**1. Preparation.** Remove the offset and band-pass 0.5–8 Hz (2nd-order Butterworth, applied with `filtfilt`). Zero-phase filtering means the beats are not shifted in time. The sign is flipped because the reflected light falls when blood volume rises. The accelerometer is filtered the same way.

**2. NLMS adaptive filter.** The last `M = 100` samples (1 s) of x, y, z are stacked into one 300-value vector. The weights `w` start at zero and are updated at every sample:

$$e(n) = d(n) - \mathbf{w}^{T}\mathbf{x}(n), \qquad \mathbf{w} \leftarrow \mathbf{w} + \mu \, \frac{e(n)\,\mathbf{x}(n)}{\epsilon + \mathbf{x}^{T}\mathbf{x}}$$

Here `d(n)` is the band-passed PPG, `x(n)` is the accelerometer vector, and `e(n)` is the output we keep: the PPG with the predicted motion removed. Dividing by `xᵀx` (the "N" in NLMS) keeps the step safe when the motion is large. `μ = 0.05` trades learning speed against noise. The same filter runs on the IR and red channels. It takes roughly 60 s to settle, so the first 60 s are excluded from the summary numbers.

**3. Heart rate.** The cleaned IR signal is cut into 8 s windows, hopping 2 s. For each window a spectrum is computed, and the score at each candidate rate is `sqrt(P(f) · P(2f))`. Combining the power at `f` and `2f` stops the estimate from locking onto half the true heart rate. A Viterbi-style tracker then picks the best path through time, searching 45–200 bpm with a maximum change of 10 bpm per step.

**4. Beat peaks (for display).** The cleaned IR signal is band-passed around the tracked heart rate, and `findpeaks` marks peaks at least 0.7 of a beat apart. Because the peak spacing comes from the spectral estimate, the peak count and the spectrum agree partly by construction, so use the peaks for display, not as independent validation.

**5. SpO₂ (rough).** `SpO₂ = 110 − 25R`, where `R = (AC/DC of red) / (AC/DC of IR)`. This is a generic textbook approximation and is **not calibrated**.

---

## Results

### Our hardware recordings

| Recording | Outcome |
|---|---|
| Recording 3 | Steady 85–86 bpm and about 99 % SpO₂ with LMS. Little motion was present in this recording. |
| Recording 2 | Heart-rate estimate sits at the 45 bpm search floor and SpO₂ is not physiological (68.9 %), so no reliable pulse was found. |

There was no reference oximeter, so the accuracy of these numbers is **not verified**.

![Main figure](results/main_figure.png)
![Zoomed view: before LMS, after LMS, and the accelerometer](results/zoomed_view.png)

### PhysioNet wrist-PPG exercise dataset (19 records)

| Metric | Value |
|---|---|
| Mean heart-rate error with LMS | 14.7 bpm (about 45 bpm without LMS) |
| Windows within 5 bpm of reference | 53 % |
| Records at or below 6 bpm error | 8 of 19 |

---

## Limitations

- **LMS fails when the heart rate is close to the step rate** (running, fast walking). The accelerometer then contains a component at the pulse frequency, so the filter removes the heartbeat along with the motion. This caused failures on about 6 of the 19 PhysioNet records. It works well on bike records and slow walks.
- **The PhysioNet settings were tuned on the same 19 records**, so the reported errors are optimistic.
- **Our hardware recording with the best result (recording 3) had little motion**, so it shows the pipeline works but does not prove strong motion removal on our hardware. A deliberate motion test is still needed.
- **SpO₂ is uncalibrated** and needs comparison against a commercial reference oximeter.
- **Beat-to-beat rates are unreliable.** Use window averages.
- Results come from a small number of recordings.

## Future work

Record with a reference oximeter alongside the sensor and run a deliberate motion test (arm swings, walking) to measure the improvement from LMS on our own hardware.

---

## Repository structure

```
├── firmware/
│   └── ppg_recorder.ino            ESP32 sketch: reads MAX30102 + motion sensor, prints CSV lines
├── matlab/
│   ├── record_ppg.m                captures serial data into recordingN.csv
│   ├── process_ppg_comparison.m    full pipeline, compares results with and without LMS
│   └── process_ppg_final.m         final pipeline with the zoomed figure (LMS only)
├── data/
│   └── recording3.csv              sample recording used by the processing scripts
├── results/                        figures
└── docs/
    └── DSP_PROJECT_PPT.pptx        project presentation
```

## How to run

**Requirements:** MATLAB with the Signal Processing Toolbox (`butter`, `filtfilt`, `findpeaks`), the Arduino IDE with ESP32 board support, and the SparkFun MAX3010x library.

1. **Record (optional, a sample recording is included).** Upload `firmware/ppg_recorder.ino` to the ESP32. Close the Serial Monitor. In `matlab/record_ppg.m`, set `PORT` to your COM port and run it. Press the EN button on the board when asked. It records for 180 s and saves a CSV.
2. **Process.** Place the CSV where MATLAB can find it, set `FILE` at the top of the processing script (for example `data/recording3.csv`), and run `process_ppg_final.m`. To see the effect of the filter, run `process_ppg_comparison.m`.
3. The scripts print the median heart rate and SpO₂ after the first 60 s. If you have reference readings from a commercial oximeter, enter them in `REF_HR` and `REF_SPO2` at the top of the script to get the error.

If a channel saturates (counts reach 262000), the script warns you. Lower `LED_CURRENT` in the sketch.

## Authors

- Lavanya
- V. Vinisha
- Pranav Nandakumar
- R Nikhil Kumar
- Amrutha

## License

MIT
