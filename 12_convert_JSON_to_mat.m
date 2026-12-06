%% STEP 1: Convert JSON from R processing to .mat
clear; clc;

% Select participants to process
pids = {'01','02','03','05','10','11','12','13','14','17','18','23','25','26','51','52','53','54','55','56','58','59','61','63'};

%pids = {'01','02','03','05','10','11','12','13','14'};
%pids = {'23','25','26','51','52','53','54','55','56','58','59','61','63'};

% Directories
data_dir = 'your_directory_containing_sessions_from_step21';

out_dir = 'your_output_directory';

if ~exist(out_dir, 'dir')
    mkdir(out_dir);
end

% Loop over participants
for i = 1:numel(pids)

    pid = pids{i};

    fprintf('\nProcessing participant %s (%d/%d)\n', ...
        pid, i, numel(pids));

    % Check that JSON exists
    json_file = fullfile(data_dir, [pid '.json']);

    if ~isfile(json_file)
        warning('JSON file not found for participant %s. Skipping.', pid);
        continue;
    end

    % Read JSON
    subject = jsondecode(fileread(json_file));

    % Basic information
    fprintf('Participant ID: %d\n', subject.ID);
    fprintf('Number of sessions: %d\n', numel(subject.Sessions));

    % Inspect first session
    s = subject.Sessions(1);

    fprintf('First session: cycle %d, phase %s\n', ...
        s.cycle, s.phase);

    fprintf('CGM points: %d\n', numel(s.CGM.time));
    fprintf('Pump points: %d\n', numel(s.Pump.value));

    % Check CGM and Pump consistency
    assert(numel(s.CGM.time) == numel(s.Pump.value), ...
        'CGM and Pump lengths do not match for participant %s.', pid);

    % Save participant
    save_file = fullfile(out_dir, sprintf('S_%s.mat', pid));

    save(save_file, 'subject');

    fprintf('Saved: %s\n', save_file);

end

fprintf('\nFinished processing selected participants.\n');


