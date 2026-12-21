clear; clc; close all;

%% ---------- Settings ----------
FILE = 'recording3.csv';
REF_HR   = [];     % optional reference from a commercial oximeter: [time_s bpm; ..4.], e.g. [10 72; 20 75]
REF_SPO2 = [];     % optional: [time_s percent; ...]
SKIP = 60;         % seconds of LMS learning time excluded from the summary medians
ZOOM_SPAN  = 15;   % seconds shown in the zoomed figure
ZOOM_START = [];   % [] = pick the quietest stretch automatically, or type a start time, e.g. 95
CLIP = 0.5;        % % of extreme values ignored when auto-scaling the y axis (hides single spikes)

Fs = 100;  M = 100;  MU = 0.05;  WIN = 8*Fs;  HOP = 2*Fs;
BPM = (45:200)';  MAXJUMP = 10;  LAMBDA = 0.1;  START_MAX_BPM = 130;  CH = 30*Fs;
nzf = @(X) X ./ max(max(X,[],1),1e-12);

%% ---------- 1. Load ----------
D = readmatrix(FILE);
D = D(all(~isnan(D),2),:);
t_us = D(:,2);  red = double(D(:,3));  ir = double(D(:,4));  acc = D(:,5:7);
N = size(D,1);  t = (0:N-1)'/Fs;
fprintf('%d samples, measured rate %.2f Hz (want about %d)\n', N, (N-1)/((t_us(end)-t_us(1))/1e6), Fs);
if max(ir) >= 262000 || max(red) >= 262000, warning('A channel is saturated: lower LED_CURRENT.'); end

%% ---------- 2. Band-pass and LMS (IR and red, same accelerometer) ----------
[b,a] = butter(2,[0.5 8]/(Fs/2),'bandpass');
ir_f  = filtfilt(b,a,-(ir  - median(ir)));
red_f = filtfilt(b,a,-(red - median(red)));
acc_f = filtfilt(b,a,acc - median(acc,1));
e_ir  = nlms_run(ir_f,  acc_f, M, MU);
e_red = nlms_run(red_f, acc_f, M, MU);

%% ---------- 3. Heart rate per 8 s window (after LMS) ----------
starts = (1:HOP:(N-WIN+1))';  tw = t(starts) + WIN/(2*Fs);
[Pi1,Pi2_1] = spec2(e_ir, starts, WIN, Fs, BPM);
hr_lms = track_hr(nzf(sqrt(nzf(Pi1).*nzf(Pi2_1))), BPM, MAXJUMP, LAMBDA, START_MAX_BPM);

%% ---------- 4. SpO2 per window (rough, uncalibrated) ----------
[Pr1,~] = spec2(e_red, starts, WIN, Fs, BPM);
spo2_lms = spo2_est(Pr1, Pi1, hr_lms, red, ir, starts, WIN, BPM);

%% ---------- 5. Clean waveform and red dots (IR, after LMS) ----------
y = zeros(N,1);  pkt = zeros(0,1);  pky = zeros(0,1);
for c0 = 1:CH:N
    c1 = min(c0+CH-1,N);  i0 = max(1,c0-6*Fs);  i1 = min(N,c1+6*Fs);
    [~,kk] = min(abs(tw - mean(t([c0 c1]))));  hrc = hr_lms(kk);  fh = hrc/60;
    [bc,ac] = butter(2,[0.7*fh min(2.5*fh,6)]/(Fs/2),'bandpass');
    ys = filtfilt(bc,ac,e_ir(i0:i1));  y(c0:c1) = ys((c0-i0+1):(c1-i0+1));  seg = y(c0:c1);
    if numel(seg) < Fs, continue, end
    [~,pk] = findpeaks(seg,'MinPeakDistance',round(0.7*60/hrc*Fs),'MinPeakProminence',0.25*std(seg));
    pkt = [pkt; t(c0+pk-1)];  pky = [pky; seg(pk)]; %#ok<AGROW>
end

%% ---------- 6. Main figure (zoomable, y axis rescales itself) ----------
figure('Name','Hardware recording','NumberTitle','off','Position',[50 50 1700 1000]);
ax(1) = subplot(5,1,1);  plot(t,ir_f);  grid on;  ylabel('counts');  title('IR PPG, band-passed, before LMS');
ax(2) = subplot(5,1,2);  plot(t,y);  hold on;  plot(pkt,pky,'r.','MarkerSize',10);  grid on;  ylabel('counts');
title('IR PPG after LMS and heart-rate-following band-pass, red dots = peaks');
ax(3) = subplot(5,1,3);  plot(t,acc_f);  grid on;  ylabel('m/s^2');  title('Motion sensor, 3 axes');
ax(4) = subplot(5,1,4);  plot(tw,hr_lms,'b-','LineWidth',1.2);  grid on;  hold on
if ~isempty(REF_HR), plot(REF_HR(:,1),REF_HR(:,2),'ko','MarkerFaceColor','k'); end
ylabel('bpm');  title('Heart rate (with LMS), reference (black)');
ax(5) = subplot(5,1,5);  plot(tw,spo2_lms,'b-','LineWidth',1.2);  grid on;  hold on
if ~isempty(REF_SPO2), plot(REF_SPO2(:,1),REF_SPO2(:,2),'ko','MarkerFaceColor','k'); end
ylabel('%');  xlabel('Time (s)');  ylim([70 105]);  title('SpO2, rough and uncalibrated (with LMS)');
linkaxes(ax,'x');  xlim(ax(1),[0 t(end)]);
addlistener(ax(1),'XLim','PostSet',@(~,~) autoY(ax(1:3),{ir_f,y,acc_f},t,CLIP));
autoY(ax(1:3),{ir_f,y,acc_f},t,CLIP);

%% ---------- 6b. Zoomed figure ----------
if isempty(ZOOM_START)
    v  = sum(acc_f.^2,2);  mv = movmean(v, ZOOM_SPAN*Fs);
    cand = find(t >= SKIP + ZOOM_SPAN/2 & t <= t(end) - ZOOM_SPAN/2);
    if isempty(cand), ZOOM_START = 0; else, [~,j] = min(mv(cand)); ZOOM_START = t(cand(j)) - ZOOM_SPAN/2; end
    zNote = 'quietest stretch';
else
    zNote = 'chosen stretch';
end
ZOOM_END = ZOOM_START + ZOOM_SPAN;
[b5,a5] = butter(2,[0.5 5]/(Fs/2),'bandpass');
ir5 = filtfilt(b5,a5,-(ir - median(ir)));      % before LMS, 0.5 to 5 Hz
e5  = filtfilt(b5,a5,e_ir);                     % after LMS,  0.5 to 5 Hz
pz  = pkt >= ZOOM_START & pkt <= ZOOM_END;

figure('Name','Zoomed view','NumberTitle','off','Position',[80 60 1600 950]);
ax2(1) = subplot(4,1,1);  plot(t,ir5);  grid on;  ylabel('counts');
title(sprintf('IR before LMS, 0.5 to 5 Hz  (%s: %.0f to %.0f s)', zNote, ZOOM_START, ZOOM_END));
ax2(2) = subplot(4,1,2);  plot(t,e5);   grid on;  ylabel('counts');
title('IR after LMS, 0.5 to 5 Hz (plain band-pass, not tied to the heart rate)');
ax2(3) = subplot(4,1,3);  plot(t,y,'LineWidth',1.2);  hold on;  plot(pkt(pz),pky(pz),'r.','MarkerSize',16);  grid on;  ylabel('counts');
title('IR after LMS + heart-rate-following band-pass, red dots = peaks');
ax2(4) = subplot(4,1,4);  plot(t,acc_f);  grid on;  ylabel('m/s^2');  xlabel('Time (s)');  title('Motion sensor, 3 axes');
linkaxes(ax2,'x');  xlim(ax2(1),[ZOOM_START ZOOM_END]);
addlistener(ax2(1),'XLim','PostSet',@(~,~) autoY(ax2(1:4),{ir5,e5,y,acc_f},t,CLIP));
autoY(ax2(1:4),{ir5,e5,y,acc_f},t,CLIP);

[~,kz] = min(abs(tw - (ZOOM_START + ZOOM_SPAN/2)));
if nnz(pz) >= 3, hr_pk = 60/median(diff(pkt(pz))); else, hr_pk = NaN; end
fprintf('\nZoom window %.1f to %.1f s (%s): peaks %.1f bpm | spectral estimate %.1f bpm\n', ZOOM_START, ZOOM_END, zNote, hr_pk, hr_lms(kz));

%% ---------- 7. Numbers ----------
use = tw > min(SKIP, tw(end)/2);
fprintf('\nWindows after the first %d s: %d\n', SKIP, sum(use));
fprintf('Heart rate median: %.1f bpm\n', median(hr_lms(use)));
fprintf('SpO2 median: %.1f%%  (rough, uncalibrated)\n', median(spo2_lms(use),'omitnan'));
if ~isempty(REF_HR)
    r1 = interp1(tw,hr_lms,REF_HR(:,1));
    fprintf('HR error vs reference: %.2f bpm\n', mean(abs(r1-REF_HR(:,2)),'omitnan'));
end
if ~isempty(REF_SPO2)
    r1 = interp1(tw,spo2_lms,REF_SPO2(:,1));
    fprintf('SpO2 error vs reference: %.2f points\n', mean(abs(r1-REF_SPO2(:,2)),'omitnan'));
end

%% ---------- Functions (keep at the end) ----------
function autoY(axs, data, t, clip)
    xl = xlim(axs(1));
    m  = t >= xl(1) & t <= xl(2);
    for k = 1:numel(axs)
        d = data{k}(m,:);  d = sort(d(~isnan(d(:))));  n = numel(d);
        if n < 10, continue, end
        lo = d(max(1,ceil(n*clip/100)));  hi = d(min(n,floor(n*(1-clip/100))));
        if hi <= lo, continue, end
        pad = 0.15*(hi-lo);
        ylim(axs(k),[lo-pad hi+pad]);
    end
end

function e = nlms_run(ppg_f, acc_f, M, mu)
    N = numel(ppg_f);  w = zeros(3*M,1);  e = zeros(N,1);
    for n = M:N
        x = acc_f(n:-1:n-M+1,:);  x = x(:);
        e(n) = ppg_f(n) - w.'*x;
        w = w + mu*e(n)*x/(1e-6 + x.'*x);
    end
end

function [Pf,P2] = spec2(x, starts, win, Fs, BPM)
    nfft = 2^15;  f = (0:nfft/2)*Fs/nfft;  h = hamming(win);
    Pf = zeros(numel(BPM),numel(starts));  P2 = Pf;
    for q = 1:numel(starts)
        seg = x(starts(q):starts(q)+win-1);  seg = (seg-mean(seg)).*h;
        X = abs(fft(seg,nfft)).^2;  X = X(1:nfft/2+1).';
        Pf(:,q) = interp1(f, X,   BPM(:)'/60).';
        P2(:,q) = interp1(f, X, 2*BPM(:)'/60).';
    end
end

function hr = track_hr(Pn, BPM, MAXJUMP, LAMBDA, START_MAX_BPM)
    bpm = BPM(:);  nb = numel(bpm);  nw = size(Pn,2);
    E = log(Pn + 1e-2);
    E(bpm>START_MAX_BPM,1) = E(bpm>START_MAX_BPM,1) - 3;
    [I,J] = ndgrid(1:nb,1:nb);
    dB = abs(bpm(I)-bpm(J));
    Tm = -LAMBDA*dB;  Tm(dB>MAXJUMP) = -inf;
    score = zeros(nb,nw);  back = ones(nb,nw);
    score(:,1) = E(:,1);
    for k = 2:nw
        [m,bp] = max(score(:,k-1) + Tm, [], 1);
        score(:,k) = m(:) + E(:,k);
        back(:,k)  = bp(:);
    end
    path = zeros(nw,1);  [~,path(nw)] = max(score(:,nw));
    for k = nw-1:-1:1, path(k) = back(path(k+1),k+1); end
    hr = bpm(path);
end

function s = spo2_est(Pred, Pir, hr, red, ir, starts, win, BPM)
    s = nan(numel(starts),1);
    for q = 1:numel(starts)
        idx = abs(BPM - hr(q)) <= 3;
        Ar = sqrt(max(Pred(idx,q)));  Ai = sqrt(max(Pir(idx,q)));
        seg = starts(q):starts(q)+win-1;
        R = (Ar/mean(red(seg))) / (Ai/mean(ir(seg)));
        s(q) = 110 - 25*R;
    end
end