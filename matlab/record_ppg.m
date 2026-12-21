clear; clc;
PORT = "COM19";  BAUD = 115200;  DUR = 180;  OUT = 'recording6.csv';

delete(serialportfind);                          % release any old connection to the port
s = serialport(PORT, BAUD, 'Timeout', 5);
configureTerminator(s,"LF");
flush(s);
fprintf('Waiting for data (press the EN button on the board now) ...\n');

rows = zeros(0,7);  shown = 0;  t0 = tic;
while toc(t0) < DUR + 20
    ln = readline(s);
    if isempty(ln) || (isstring(ln) && ismissing(ln))
        if isempty(rows) && toc(t0) > 20
            clear s
            error('No data after 20 s. Check: Serial Monitor closed, EN pressed, port number, sensor wires.');
        end
        continue
    end
    ln = strtrim(ln);
    if shown < 6, fprintf('board says: %s\n', ln);  shown = shown + 1; end
    v = sscanf(ln,'%f,%f,%f,%f,%f,%f,%f')';
    if numel(v) == 7
        if isempty(rows), t0 = tic;  fprintf('Data is flowing. Recording %d s ...\n', DUR); end
        rows(end+1,:) = v; %#ok<AGROW>
        if toc(t0) >= DUR, break; end
    end
end
clear s
writematrix(rows, OUT);

t_us = rows(:,2);  dt = diff(t_us)/1e3;
fprintf('Saved %d samples to %s\n', size(rows,1), fullfile(pwd,OUT));
fprintf('Average rate %.1f Hz (want about 100) | gaps over 15 ms: %d\n', ...
    (size(rows,1)-1)/((t_us(end)-t_us(1))/1e6), sum(dt>15));
fprintf('IR from %d to %d | red from %d to %d\n', ...
    min(rows(:,4)), max(rows(:,4)), min(rows(:,3)), max(rows(:,3)));
