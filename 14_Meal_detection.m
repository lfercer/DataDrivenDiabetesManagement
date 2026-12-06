clear all
close all
clc

%% LOG CONSOLE OUTPUT
log_dir = fullfile(cd, 'logs');
if ~isfolder(log_dir), mkdir(log_dir); end
log_file = fullfile(log_dir, ['Meal_detection_' datestr(now,'yyyymmdd_HHMMSS') '.txt']);
diary(log_file); diary on
fprintf('Meal_detection run: %s | h_before = %g, h_after = %g\n', datestr(now), 2, 5);


% Data preprocessing
 
% Data files
data_folder = 'Data';
files=dir(fullfile([cd, '/', data_folder],'*.mat'));
% NOTE: in the folder, keep only data files!

disp(' ')
disp('WAIT: ')
disp('Did you change the saving folder? ')
disp('If not please press Ctrl+C. Otherwise continue.')
pause
disp('Thank you.')
disp(' ')

% folder to save
folder = 'your_directory';
% NOTE: carefully watch where the version is saving stuffs!            

% Pause
flag_pause_main = 1; % 1=pause, 0=No
flag_pause_extracted = 0;

% plot
flag_plot_main = 0;  % 1=plot, 0=No
flag_plot_extracted = 0; 

% save

flag_save = 1;  % 1=save, 0=No

% Meal count
Meal_counter = 0; 
Meal_counter_tot = 0;
Meal_counter_HF = 0;
Meal_counter_LF = 0;
Meal_counter_HP = 0;
Meal_counter_LP = 0;

% Estimation window
%% ---- HERE SELECT THE IDENTIFICATION WINDOW OF YOUR MEALS --- %%
% EG. here I put 1 hour before to +4 postprandial hours after
h_before = 2; % [h] -> 60 min before
h_after  = 5; % [h] -> 240 min after
%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%

% Hours before the meal from another meal
h_before_meal = h_before + h_after;  % [h] % 1-> estimation window + 4-> glucose digestion
% Hours after the meal from another meal
h_after_meal  = h_after;     % [h] % 4-> estimation window

% Hours before the meal from a snack (used in the integration) 
h_before_snack = 1; % [h] % extract snacks 2 hours before the first CGM datum

% Amount thresholds
Carb_thr = 50; % [%]
Fat_thr  = 30; % [%]
Prot_thr = 30; % [%]

% CGM compliance thr
CGM_compliance_thr = 85;  % [%]

% Tolerance for bolus pump correspondence
Bolus_pump_time_tolerance = 5; % [min]
Bolus_pump_unit_tolerance = 5; % [%]

% Distance from meals to merge
dist_meal_to_merge = 32; % [min]

% Maximum number of calibration in one CGM profile
max_calibration_windows = 4; % (usually between 1 to 3, 4 rare, 5 very very rare)


% load calibration times
load Calibrations.mat

n_cal_windows_all = [];
flag_pause_cal = 0;

for sub=1:length(files)
    %% Load data
    load([data_folder, '/', files(sub).name]);

    ID = num2str(ID);

    Meal_accepted_time = [];
    text = ['----- SUBJECT - ' ID,' -----'];
    disp(' ')
    disp(text)
    disp(' ')
    disp(['BW=', num2str(Demographics.Weight), ...
        'kg,  Age=', num2str(round(Demographics.Age)), 'yr '])
    disp(' ')
    
    %% Correction to overlapping Meals 
    
    if sum(diff(Meal.time(:,1))==0)
        index = find(diff(Meal.time(:,1))==0);
        Meal.time(index+1,1) = Meal.time(index+1,1) + 1/(60*24);
    end    
    
   
    %% Extract Calibartions 

    curr_sbj_num = str2double(ID);
    Curr_calibrations = Calibrations(Calibrations(:,1)==curr_sbj_num,:);
     
    day_0 = floor(datenum(CGM.time(1))); % first day in date-num

    if ~isempty(Curr_calibrations)
        Curr_calib_time = day_0 + Curr_calibrations(:,4) + Curr_calibrations(:,5)./(24*60); % date-num
        Curr_calib_val  = Curr_calibrations(:,6); % mg/dL
    else
         Curr_calib_time = []; % date-num
         Curr_calib_val  = []; % mg/dL
    end


    %% 1) Looking for meals away from OTHER MEALS (but NOT from SNACKS)
    
    % non-snacks
    Meal_index = Meal.type_num ~= 4;
    
    % Merge meals that stay from 30 min to the 1st 
    diff_time_index = diff((Meal.time(Meal_index,1)-Meal.time(1,1))*24*60)...
                            < dist_meal_to_merge;
    while sum(diff_time_index)>0
        
        Only_meal_time = Meal.time(Meal_index,1);
        
        meal_index_1 = find(diff_time_index,1,'first');
        meal_index_2 = meal_index_1+1;
        
        index_to_merge_1 = find(Meal.time(:,1) == Only_meal_time(meal_index_1));
        index_to_merge_2 = find(Meal.time(:,1) == Only_meal_time(meal_index_2));
        
        % merge
        Meal.carb(index_to_merge_1)    = Meal.carb(index_to_merge_1)    + ...
            Meal.carb(index_to_merge_2);
        Meal.protein(index_to_merge_1) = Meal.protein(index_to_merge_1) + ...
            Meal.protein(index_to_merge_2);
        Meal.fat(index_to_merge_1)     = Meal.fat(index_to_merge_1)     + ...
            Meal.fat(index_to_merge_2);
        
        % remove 
        Meal.time(index_to_merge_2,:)    = [];
        Meal.type_num(index_to_merge_2)  = [];
        Meal.type_name(index_to_merge_2) = [];
        Meal.carb(index_to_merge_2)      = [];
        Meal.protein(index_to_merge_2)   = [];
        Meal.fat(index_to_merge_2)       = [];
        
        % non-snacks (updated)
        Meal_index = Meal.type_num ~= 4;
        diff_time_index = diff((Meal.time(Meal_index,1)-Meal.time(1,1))*24*60)<30;
    end
    
     
    Meal_counter_tot = Meal_counter_tot +sum(Meal_index);
    
    t_start = -h_before_meal*60; t_end = (CGM.time(end)-CGM.time(1))*24*60; % [min]
    Meal_time = (Meal.time(Meal_index,1)-CGM.time(1))*24*60; %[min]
    
    % for the current subject: only identified as non-snacks
    Curr_meal_time   = Meal.time(Meal_index,1);
    Curr_meal_type   = Meal.type_name(Meal_index);
    Curr_meal_carb   = Meal.carb(Meal_index);
    Curr_meal_prot   = Meal.protein(Meal_index);
    Curr_meal_fat    = Meal.fat(Meal_index);
    n_meals          = length(Meal_index);
        
   
    
    % after another meal
    Meal_distafter  = diff([t_start; Meal_time]) > h_before_meal*60; 
    % before another meal
    Meal_distbefore = diff([Meal_time; t_end]) > h_after_meal*60; 
    
    Meal_accepted = Meal_distafter & Meal_distbefore;

    if sum(Meal_accepted)>0 
    
    % for the current subject: only accepted
    Curr_meal_time   = Curr_meal_time(Meal_accepted,1);
    Curr_meal_type   = char(Curr_meal_type(Meal_accepted));
    Curr_meal_carb   = Curr_meal_carb(Meal_accepted);
    Curr_meal_prot   = Curr_meal_prot(Meal_accepted);
    Curr_meal_fat    = Curr_meal_fat(Meal_accepted);
    Curr_meal_amount = Curr_meal_carb+Curr_meal_prot+Curr_meal_fat;
    Curr_meal_index  = 1:n_meals;
    Meal_accepted_time = [];
    
    for i = 1:length(Curr_meal_time)
        
        % detect the day for selecting the right error law -> ADAPTED FROM ORIGINAL CODE,
        % since I am cutting windows on meal test days
        %day = floor(Curr_meal_time(i) - CGM.time(1)) +1; % nr. of days wearing CGM
        %disp([datestr(Curr_meal_time(i)), '  Day: ', num2str(day)])

        % Sensor age at the time of the candidate meal [days]
        valid_insertions = sensor_inserted_time( ...
            sensor_inserted_time <= Curr_meal_time(i));
        
        if isempty(valid_insertions)
            warning('No sensor insertion timestamp available before meal: %s', ...
                datestr(Curr_meal_time(i)));
        
            disp('Meal skipped: CGM sensor age cannot be determined.')
            continue
        end
        
        last_sensor_insertion = max(valid_insertions);
        
        % Continuous elapsed time since sensor insertion
        day = Curr_meal_time(i) - last_sensor_insertion;
        
        disp([datestr(Curr_meal_time(i)), ...
              ' | Sensor insertion: ', datestr(last_sensor_insertion), ...
              ' | Sensor age: ', num2str(day, '%.2f'), ' days'])

        
        meal_num = Curr_meal_index(Meal.time(:,1) == Curr_meal_time(i));
        
        if meal_num < 10
            meal_num = ['0', num2str(meal_num)];
        else
            meal_num = num2str(meal_num);
        end
        
        disp([ID,'_',meal_num])
        disp(['Meal type: ', Curr_meal_type(i,:)])
        
        Carb_percentage = 100*Curr_meal_carb(i)/Curr_meal_amount(i);
        Carb_type = 'LC';
        if Carb_percentage > Carb_thr
            Carb_type = 'HC';
        end
        
        Fat_percentage  = 100*Curr_meal_fat(i)/Curr_meal_amount(i);
        Fat_type = 'LF';
        if Fat_percentage > Fat_thr
            Fat_type = 'HF';
        end
        
        Prot_percentage  = 100*Curr_meal_prot(i)/Curr_meal_amount(i);
        Prot_type = 'LP';
        if Prot_percentage > Prot_thr
            Prot_type = 'HP';
        end
        
        Composition_presence = ~(isnan(Carb_percentage) || ...
            isnan(Prot_percentage) || isnan(Fat_percentage));
        
        if Composition_presence
            disp(['Meal composition: ',Carb_type,'/',Fat_type,'/',Prot_type])
        else
            disp('Missing information about meal composition')
        end
         
        
    %% 2) Check CGM compliance
       
        temp_time     = (CGM.time-Curr_meal_time(i))*24*60; % [min]
        CGM_index     = temp_time>(-h_before*60-1) & ...
                        temp_time<(h_after*60+1);           % logical
        Curr_CGM_time = CGM.time(CGM_index);                % [min]
        Curr_CGM_meas = CGM.value(CGM_index);               % [mg/dL]
        
        CGM_compliance = 100*sum(~isnan(Curr_CGM_meas))/((h_before+h_after)*60/5+1); % 63 = CGM in 5h and 15 min + 1; % [%]
        disp(['CGM Compliance = ', num2str(CGM_compliance), ' %'])
      
        CGM_compliance_accepted = 1;
        if CGM_compliance < CGM_compliance_thr
            CGM_compliance_accepted = 0;
        end
    
    %% 3) Check carb amount in the meal
    
    Carb_presence = Carb_percentage > 0; 
    
    %% 4) Skip meal if an unreasonable bolus is present close to the meal
    
    pump_time = (Pump.time - Curr_meal_time(i))*24*60;
    Reasonable_pump_bolus = ... 
        sum(Pump.value(pump_time>-5*60 & pump_time<5*60)>30)==0;    
    
    %% Meal count and save
    
    if CGM_compliance_accepted &&...
            Carb_presence && Composition_presence &&...
            Reasonable_pump_bolus

        % Data preprocessing
        data = data_extraction_fun(h_before,h_after,h_before_snack,ID,day,...
            Demographics,Meal,CGM,SMBG,Pump,str2double(meal_num),...
            Curr_calib_time, Curr_calib_val, max_calibration_windows,...
            flag_pause_extracted,flag_plot_extracted);
        
    else
        data = [];
    end 
            

    % Data saving
    if flag_save == 1 && ~isempty(data)
        save([folder,'\sbj_', num2str(str2double(ID)),'_',meal_num],'data')
        % Meal counting
        Meal_counter = Meal_counter + 1;
        Meal_accepted_time = [Meal_accepted_time, Curr_meal_time(i)];
        disp('MEAL ACCEPTED AND SAVED')
    elseif ~isempty(data)
        % Meal counting
        Meal_counter = Meal_counter + 1;
        
        if data.fat/data.BW >=550
        Meal_counter_HF = Meal_counter_HF +1;
        elseif data.fat/data.BW <=250
        Meal_counter_LF = Meal_counter_LF +1;
        end
        
        if data.prot/data.BW >=650
        Meal_counter_HP = Meal_counter_HP +1;
        elseif data.prot/data.BW <=300
        Meal_counter_LP = Meal_counter_LP +1;
        end
        
        Meal_accepted_time = [Meal_accepted_time, Curr_meal_time(i)];
        disp('MEAL ACCEPTED BUT NOT SAVED')
        
        if isempty(data.t_SMBG_cal)
            n_cal_windows_curr = 1; % solo a0,b0
        elseif data.t_SMBG_cal(1) <= data.t_CGM(1)
            n_cal_windows_curr = length(data.t_SMBG_cal); % tutte con a0,a1,b0
        elseif data.t_SMBG_cal(1) > data.t_CGM(1)
            n_cal_windows_curr = length(data.t_SMBG_cal) +1; % tutte con a0,a1,b0, tranne la prima
        end
        n_cal_windows_all = [n_cal_windows_all, n_cal_windows_curr];

        if n_cal_windows_curr > 3
            flag_pause_cal = 1;
        end


    elseif isempty(data)
        disp('MEAL NOT ACCEPTED')
    end
        
    disp(' ')
        
        
    end %for
    end %if
    
    %% Extended boli
    
    Extended_boli      = [];
    Extended_boli_time = [];
    
    very_small = 1e-9;
    
    if sum(Pump.extra.calculated_bolus_square>0)>0
        index_extened_boli = Pump.extra.calculated_bolus_square>0;
        curr_extened_boli = Pump.extra.calculated_bolus_square(...
            index_extened_boli);
        curr_extened_time = Pump.extra.calculated_bolus_duration(...
            index_extened_boli);
        pump_time_square = Pump.time(index_extened_boli);
        Extended_boli = NaN;
        Extended_boli_time = Pump.time(1);
        for i = 1:length(curr_extened_boli)
            Extended_boli = [Extended_boli ...
                0 curr_extened_boli(i)... /curr_extened_time(i) ...
                curr_extened_boli(i)... /curr_extened_time(i)
                0 NaN]; % [U]
            Extended_boli_time = [Extended_boli_time ... 
                pump_time_square(i) pump_time_square(i)+very_small ... 
                pump_time_square(i)+curr_extened_time(i)/(60*24)-very_small...
                pump_time_square(i)+curr_extened_time(i)/(60*24) ...
                pump_time_square(i)+curr_extened_time(i)/(60*24)+very_small]; %[gg]
        end
        
    end
    
end



diary off
fprintf('Log saved to %s\n', log_file);
