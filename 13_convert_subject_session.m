%% STEP 2: convert subject sessions (S_xx.mat) into one .mat file per session
% Output files contain: ID, Demographics, CGM, SMBG, Meal, Pump
% (the variables expected by Meal_detection / data_extraction_fun)
% Run it before calling to Meal_detection
clear; clc; close all;

root    = 'your_directory';
src_dir = fullfile(root, 'Data_subjects');   % S_05.mat, S_06.mat, ...
out_dir = fullfile(root, 'Data');            % what Meal_detection.m reads
if ~exist(out_dir, 'dir'), mkdir(out_dir); end

sel_sessions = {};   % {} = all sessions, or e.g. {'c1_ML'} or {'c1_EF','c1_PO'}
use_datenum  = true;        % true: add the real start date, so datestr/datenum work

files = dir(fullfile(src_dir, 'S_*.mat'));
for f = 1:numel(files)
    S = load(fullfile(files(f).folder, files(f).name), 'subject');
    subject = S.subject;

    for k = 1:numel(subject.Sessions)
        s = subject.Sessions(k);

        % MOD 1: Sessions has no 'name' field (unnamed R list) -> build it here
        s.name = sprintf('c%d_%s', s.cycle, s.phase);

        if ~isempty(sel_sessions) && ~ismember(s.name, sel_sessions), continue; end

        % unique ID per session, e.g. subject 5, cycle 1, ML -> 513
        phase_num = find(strcmp(s.phase, {'EF','PO','ML'}));
        ID = subject.ID*100 + s.cycle*10 + phase_num;

        t_off = 0;
        if use_datenum, t_off = t0_to_datenum(s.meta.t0); end

        Demographics     = subject.Demographics;

        % Sensor insertion timestamps
        si = s.meta.sensor_inserted_time;
        
        if ischar(si)
            si = {si};
        elseif isstring(si)
            si = cellstr(si);
        end
        
        if isempty(si)
            sensor_inserted_time = [];
        else
            sensor_inserted_time = datenum(si, 'yyyy-mm-dd HH:MM:SS');
            sensor_inserted_time = sensor_inserted_time(:);
        end


        CGM  = struct('time',  s.CGM.time(:)  + t_off, 'value', s.CGM.value(:));
        SMBG = struct('time',  s.SMBG.time(:) + t_off, 'value', s.SMBG.value(:));
        n    = numel(CGM.time);
        p = s.Meal.protein;  if isempty(p), p = 0; end   % NA -> null -> [] after jsondecode
        ft = s.Meal.fat;     if isempty(ft), ft = 0; end
        
        tn = s.Meal.type_name;
        if ischar(tn), tn = {tn}; end
        tn = tn(:);
        
        p  = s.Meal.protein(:);  p(isnan(p))   = 0;
        ft = s.Meal.fat(:);      ft(isnan(ft)) = 0;
        if isempty(p),  p  = zeros(size(s.Meal.time(:))); end
        if isempty(ft), ft = zeros(size(s.Meal.time(:))); end
        
        Meal = struct('time',      s.Meal.time(:) + t_off, ...
                      'type_num',  s.Meal.type_num(:), ...
                      'type_name', {tn}, ...
                      'carb',      s.Meal.carb(:), ...
                      'protein',   p, ...
                      'fat',       ft);

        % MOD 2: Pump.extra.basal_rate is required by data_extraction_fun.
        % Pump.value = U delivered per CGM interval -> divide by interval [h] to get U/h
        dt_days = diff(CGM.time);
        dt_h    = [dt_days; median(dt_days)] * 24;          % interval length [h]
        basal_rate = s.Pump.value(:) ./ dt_h;               % [U/h]

        Pump = struct('time',  CGM.time, ...
                      'value', s.Pump.value(:), ...
                      'extra', struct( ...
                          'basal_rate',                basal_rate, ...
                          'calculated_bolus_tot',      zeros(n,1), ...
                          'calculated_bolus_square',   zeros(n,1), ...
                          'calculated_bolus_duration', zeros(n,1), ...
                          'calculated_bolus_normal',   NaN(n,1)));

        assert(numel(CGM.time) == numel(Pump.value), 'Length mismatch in %s', s.name);

        save(fullfile(out_dir, sprintf('%d.mat', ID)), ...
        'ID', 'Demographics', 'CGM', 'SMBG', 'Meal', 'Pump', ...
        'sensor_inserted_time');
        fprintf('Saved %d.mat  (%s, %s)\n', ID, s.name, s.phase);
    end
end

% -------------------------------------------------------------------------
% MOD 3 (when calling the extraction function, not needed here):
%   data_extraction_fun needs ID as a CHAR when flag_plot = 1, e.g.
%   d = data_extraction_fun(8,8,2, num2str(ID), 3, Demographics, Meal, CGM, ...
%           SMBG, Pump, 1, [], [], 5, 0, 1);
%   Use h_before = h_after = 8 so the window matches the +-8 h pump data.
% -------------------------------------------------------------------------

function d = t0_to_datenum(t0)
try,   d = datenum(t0, 'yyyy-mm-dd HH:MM:SS');
catch, d = datenum(t0, 'yyyy-mm-dd');   % R drops the time when it is exactly 00:00:00
end
end
