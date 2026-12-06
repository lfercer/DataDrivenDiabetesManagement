function data = data_extraction_fun(h_before,h_after,h_before_snack,ID,day,...
    Demographics,Meal,CGM,SMBG,Pump,meal_num,calib_time,calib_val,...
    max_calibration_windows,flag_pause,flag_plot)

% subject ID
data.ID = ID;
data.meal_num = meal_num;

% Reference time
t_reference = Meal.time(meal_num ,1); 

data.t_reference = t_reference;

% Demographics
data.BW     = Demographics.Weight;     % [kg]
data.BMI    = Demographics.BMI;        % [kg/m^2]
data.Age    = Demographics.Age;        % [yr]
data.Height = Demographics.Height;     % [cm]
data.Sex    = Demographics.Sex;        % [F=1 M=2]

% Meal 
data.meal_time   = 0; % [min]
data.meal_type   = Meal.type_name(meal_num);       % string
data.carb        = Meal.carb(meal_num)*1000;       % [mg]
data.prot        = Meal.protein(meal_num)*1000;    % [mg]     
data.fat         = Meal.fat(meal_num)*1000;        % [mg]
data.meal_amount = data.carb+data.prot+data.fat;   % [mg]
data.carb_perc   = 100*data.carb/data.meal_amount; % [%]
data.prot_perc   = 100*data.prot/data.meal_amount; % [%]
data.fat_perc    = 100*data.fat/data.meal_amount;  % [%]


% correction to end before (for calibrations/snacks happening close to the
% end)
% =========================================================================

 %% EXAMPLE:
% if ID is 9999 and meal_num is 1
%     h_after = h_after-8/60; %remove 7 min 
% end

% =========================================================================


% Snacks
snack_time   = (Meal.time(Meal.type_num == 4, 1) - t_reference)*60*24;
snack_index  = snack_time>(-(h_before + h_before_snack)*60-1) & snack_time<(h_after*60+1); % logical
snack_values = Meal.carb(Meal.type_num == 4);
data.t_snack = snack_time(snack_index);        % [min]
data.snack   = snack_values(snack_index)*1000; % [mg]

% removal of Snacks NaN or w/out carbs
snack_index_wcarb = data.snack > 0;
data.t_snack = data.t_snack(snack_index_wcarb); % [min]
data.snack   = data.snack(snack_index_wcarb);   % [mg]

% CGM measurements
t_CGM         = (CGM.time - t_reference)*60*24;             % [min]
CGM_index     = t_CGM>(-h_before*60-1) & ...
                t_CGM<(h_after*60+1);                       % logical
data.t_CGM    = t_CGM(CGM_index);                           % [min]
data.CGM      = CGM.value(CGM_index);                       % [mg/dL]



% Remove CGM NaN data
data.t_CGM    = data.t_CGM(~isnan(data.CGM));
data.CGM      = data.CGM(~isnan(data.CGM));
t_start       = data.t_CGM(1);
data.t_span   = [t_start data.t_CGM(end)];                  % [min]
data.Gs_start = data.CGM(1);                                % [mg/dL]

% Clean CGM data
% =========================================================================
%% Here you can manually clean CGM data (by removing chunks)
%% EXAMPLE:
% if ID is 9999 and meal_num is 1
%     index_CGMremoved = data.t_CGM > 194 & data.t_CGM < 200; % min
%     data.CGM(index_CGMremoved)   = [];
%     data.t_CGM(index_CGMremoved) = []; 
% end
% =========================================================================

% CGM derivative 30 min before the meal
[~, index_minus30] = min(abs(data.t_CGM-(-30)));
[~, index_zero   ] = min(abs(data.t_CGM));
t_minus30   = data.t_CGM(index_minus30);
t_zero      = data.t_CGM(index_zero);
CGM_minus30 = data.CGM(index_minus30);
CGM_zero    = data.CGM(index_zero);
CGM_der_30minbefore = (CGM_zero-CGM_minus30)/(t_zero-t_minus30);
%disp(['CGM_der -30 min: ',num2str(CGM_der_30minbefore)]);

% CGM derivative 30 min after the meal
[~, index_plus30] = min(abs(data.t_CGM-30));
t_plus30   = data.t_CGM(index_plus30);
CGM_plus30 = data.CGM(index_plus30);
CGM_der_30minafter = (CGM_zero-CGM_plus30)/(t_zero-t_plus30);
%disp(['CGM_der +30 min: ',num2str(CGM_der_30minafter)])

% return if CGM data starts after the meal
if data.t_CGM(1)>0
    data = [];
    disp('First CGM point started after the meal (session discarded)')
    return
else       

    if abs(CGM_der_30minbefore)>=1 %[mg/dL/min] 
        disp('CGM data are unstable before the meal')
    end
    if CGM_der_30minafter<=-1 %[mg/dL/min] 
        disp('CGM data are lowering after the meal')
    end

% CGM derivative at the start (WLS)
regr_time_max = 15; % min (+/- 15)
regr_index = t_CGM>=t_start-regr_time_max & t_CGM<=t_start+regr_time_max;

Y = CGM.value(regr_index);
X_2 = t_CGM(regr_index); 
X_2 = X_2(~isnan(Y));
Y = Y(~isnan(Y));
X = [ones(length(Y),1) X_2];
B = (X'*X)\(X'*Y);
data.Gs_der_start = B(2); % [mg/dL/min]

% SMBG measurements
t_SMBG         = (SMBG.time - t_reference)*60*24;           % [min]
SMBG_index     = t_SMBG>(-h_before*60-1) & ...
                t_SMBG<(h_after*60+1);                      % logical
data.t_SMBG    = t_SMBG(SMBG_index);                        % [min]
data.SMBG      = SMBG.value(SMBG_index);                    % [mg/dL]

% Remove CGM NaN data
data.t_SMBG    = data.t_SMBG(~isnan(data.SMBG));
data.SMBG      = data.SMBG(~isnan(data.SMBG));

% adjust SMBG vector
if ~isempty(data.SMBG)
    % use only SMBG inside t_span
if data.t_SMBG(1) < data.t_span(1) || data.t_SMBG(end) > data.t_span(end)
    index_smbg   = data.t_SMBG > data.t_span(1) & ...
                                            data.t_SMBG < data.t_span(end);
    data.t_SMBG  = data.t_SMBG(index_smbg);
    data.SMBG    = data.SMBG(index_smbg);
end
% remove SMBG in the same time point
SMBG_diff = diff(data.t_SMBG)==0;
if sum(SMBG_diff) > 0
   index_one_to_length_smbg = 1:length(data.SMBG)-1;
   index_double_SMBG = index_one_to_length_smbg(SMBG_diff);
   for k = sum(SMBG_diff):-1:1
       data.SMBG(index_double_SMBG(k)) = 0.5*...
       (data.SMBG(index_double_SMBG(k))+data.SMBG(index_double_SMBG(k)+1));
       data.SMBG(index_double_SMBG(k)+1) = [];
   end
   data.t_SMBG = unique(data.t_SMBG);
end
end

% SMBG for calibration
t_SMBG_cal      = (calib_time - t_reference)*60*24;          % [min]
% sort SMBG for calibration
[t_SMBG_cal, index_cal_sorted] = sort(t_SMBG_cal);
SMBG_val = calib_val(index_cal_sorted);

% Add/remove/substitute SMBG calibrations
% =========================================================================
%% EXAMPLE:
% if ID is 9999 and meal_num is 1
%      % add SMBG calibration
%     t_SMBG_cal = 190; % min
%     SMBG_val   = 132; % mg/dL
% end
%%

index_last_SMBG_cal = find(t_SMBG_cal<(-h_before*60),1,"last"); % extract last SMBG_cal before meal
% remove if last_SMBG_cal is more than 12h before the meal
if t_SMBG_cal(index_last_SMBG_cal)<-12*60
    index_last_SMBG_cal = [];
end
% correct if no SMBG_cal are present before meal
if isempty(index_last_SMBG_cal)
    SMBG_cal_index  = t_SMBG_cal>=(-h_before*60-1) & ...
                      t_SMBG_cal<(h_after*60+1);                 % logical
else
    SMBG_cal_index  = t_SMBG_cal>=t_SMBG_cal(index_last_SMBG_cal) & ...
                      t_SMBG_cal<(h_after*60+1);                 % logical
end
data.t_SMBG_cal = t_SMBG_cal(SMBG_cal_index);                % [min]
data.SMBG_cal   = SMBG_val(SMBG_cal_index);                 % [mg/dL]

% Remove SMBG NaN data
data.t_SMBG_cal    = data.t_SMBG_cal(~isnan(data.SMBG_cal));
data.SMBG_cal      = data.SMBG_cal(~isnan(data.SMBG_cal));

% Merge SMBG for calibration closer than 10 min
flag_SMBG_cal_notok = true;
while flag_SMBG_cal_notok
    delta_cal = data.t_SMBG_cal(2:end)-data.t_SMBG_cal(1:end-1);
    [min_delta_cal, index_min_delta_cal] = min(delta_cal);
    if min_delta_cal<10 % min
        data.t_SMBG_cal(index_min_delta_cal)   = (data.t_SMBG_cal(index_min_delta_cal)+data.t_SMBG_cal(index_min_delta_cal+1))/2;
        data.SMBG_cal(index_min_delta_cal)     = (data.SMBG_cal(index_min_delta_cal)+data.SMBG_cal(index_min_delta_cal+1))/2;
        data.t_SMBG_cal(index_min_delta_cal+1) = [];
        data.SMBG_cal(index_min_delta_cal+1)   = [];
    else
        flag_SMBG_cal_notok = false;
    end
end

% return if number of claibration is more than max_calibration_windows 
if isempty(data.t_SMBG_cal)
    n_cal_windows_curr = 1; % solo a0,b0
elseif data.t_SMBG_cal(1) <= data.t_CGM(1)
    n_cal_windows_curr = length(data.t_SMBG_cal); % tutte con a0,a1,b0
elseif data.t_SMBG_cal(1) > data.t_CGM(1)
    n_cal_windows_curr = length(data.t_SMBG_cal) +1; % tutte con a0,a1,b0, tranne la prima
end
if n_cal_windows_curr>max_calibration_windows
    data = [];
    disp(['There are more than ',num2str(max_calibration_windows),' calibrations in this CGM profile'])
    % pause
    return
end

% Claibration windows
length_tCGM = length(data.t_CGM);
data.cal_window = false(0); % calibration index matrix (one row per window)
data.index_err_par = false(0); % vector for fixing (= 0) or estimating an error parameter (= 1)
data.t_cal = {}; % cell array with the time to molptiply parameter a1 

if isempty(data.SMBG_cal)

    data.cal_window = true(1,length_tCGM); % no correction for calibration in this window
    data.t_cal{1} = 0; % no temporal drift parameters
    data.index_err_par = [true false true]; % a0 = y, a1 = n, b0 = y

elseif data.t_SMBG_cal(1) <= data.t_CGM(1)
    
    t_SMBG_cal_end = [data.t_SMBG_cal; data.t_CGM(end)+1];
    for i = 1:n_cal_windows_curr
        index_curr_window = (data.t_CGM>=t_SMBG_cal_end(i) & data.t_CGM<t_SMBG_cal_end(i+1))';
        data.cal_window = [data.cal_window; index_curr_window]; 
        data.index_err_par = [data.index_err_par, true true true]; % a0 = y, a1 = y, b0 = y
        data.t_cal{i} = data.t_CGM(index_curr_window)-data.t_SMBG_cal(i); 
    end

elseif data.t_SMBG_cal(1) > data.t_CGM(1)

    t_SMBG_cal_end = [data.t_SMBG_cal; data.t_CGM(end)+1];
    index_curr_window = (data.t_CGM < t_SMBG_cal_end(1))';
    data.cal_window = [data.cal_window; index_curr_window]; 
    data.index_err_par = [data.index_err_par, true false true]; % a0 = y, a1 = n, b0 = y
    data.t_cal{1} = data.t_CGM(index_curr_window)-data.t_SMBG_cal(1); 
    
    for i = 1:n_cal_windows_curr-1
        index_curr_window = (data.t_CGM>=t_SMBG_cal_end(i) & data.t_CGM<t_SMBG_cal_end(i+1))';
        data.cal_window = [data.cal_window; index_curr_window]; 
        data.index_err_par = [data.index_err_par, true true true]; % a0 = y, a1 = y, b0 = y
        data.t_cal{i+1} = data.t_CGM(index_curr_window)-data.t_SMBG_cal(i); 
    end

end

data.t_pump_bolus = (Pump.time-t_reference)*24*60;              % [min]
data.pump_bolus   = Pump.value*1000;                            % [mU]

% Remove NaN and Negative Pump data
index_pump_bolus  = data.pump_bolus > 0;
data.t_pump_bolus = data.t_pump_bolus(index_pump_bolus);
data.pump_bolus   = data.pump_bolus(index_pump_bolus);
% Correction for too high pump_bolus
data.pump_bolus(data.pump_bolus>30000) = ...
        data.pump_bolus(data.pump_bolus>30000)./10;


% Insulin squared boli
if sum(Pump.extra.calculated_bolus_square>0)>0
    
    not_zero_squared_index = Pump.extra.calculated_bolus_square>0;
    data.squared_boli = Pump.extra.calculated_bolus_square(...
        not_zero_squared_index);                % [U]
    data.squared_boli = 1000*data.squared_boli; % [mU]
    data.duration_squared_boli = round(Pump.extra.calculated_bolus_duration(...
        not_zero_squared_index)); % [min]
    data.time_squared_boli = (Pump.time(...
        not_zero_squared_index)-t_reference)*24*60; % [min]

    data.micro_sq_boli = [];
    data.t_micro_sq_boli = [];
    for i=1:length(data.squared_boli)
        t_micro_sq_boli_temp(1) = data.time_squared_boli(i);
        micro_sq_boli_temp(1) = data.squared_boli(i)/data.duration_squared_boli(i);
        for j=1:data.duration_squared_boli(i)-1
            t_micro_sq_boli_temp(j+1) = t_micro_sq_boli_temp(j)+1;
            micro_sq_boli_temp(j+1) = micro_sq_boli_temp(1);
        end
        data.micro_sq_boli = [data.micro_sq_boli micro_sq_boli_temp]; % [mU/min]
        data.t_micro_sq_boli = [data.t_micro_sq_boli t_micro_sq_boli_temp]; % [min]
    end
    
    [data.t_pump_bolus_new, index_pump_time] = sort([data.t_pump_bolus; data.t_micro_sq_boli']);
    [~,index_pump_time] = sort(index_pump_time);
    lp1 = length(data.t_pump_bolus);
    lp2 = length(data.t_micro_sq_boli);
    data.pump_bolus_new = NaN(1,lp1+lp2);
    data.pump_bolus_new(index_pump_time(1:lp1)) = data.pump_bolus;  % [mU]
    data.pump_bolus_new(index_pump_time(lp1+1:lp2+lp1)) = data.micro_sq_boli; % [mU]
    
    time_pump_diff = data.t_pump_bolus_new - [data.t_pump_bolus_new(2:end); 0];
    double_pump_input = abs(time_pump_diff) < 0.05; %3secs
    if sum(double_pump_input) > 0
        double_pump_input2 = [false; double_pump_input(1:end-1)]; 
        data.pump_bolus_new(double_pump_input) = ...
            data.pump_bolus_new(double_pump_input)+data.pump_bolus_new(double_pump_input2);
        data.pump_bolus_new(double_pump_input2) = [];
        data.t_pump_bolus_new(double_pump_input2) = [];
    end

    data.pump_bolus = data.pump_bolus_new;
    data.t_pump_bolus = data.t_pump_bolus_new;
    clear data.pump_bolus_new data.t_pump_bolus_new
end

% Mean insulin infusion
index_infusion = data.t_pump_bolus>(-(h_before+2)*60-1) & ...
    data.t_pump_bolus<(h_after*60+1);
infused_bolus = data.pump_bolus(index_infusion);
infusion_time = data.t_pump_bolus(index_infusion);
infused_bolus(infused_bolus>500) = 500; %500; % [mU] 
data.mean_pump_infusion = sum(infused_bolus)/(infusion_time(end)- ...
    infusion_time(1)+4); %[mU/min]

% Basal Rate
data.basal_rate = Pump.extra.basal_rate(Pump.extra.basal_rate>0);   %[U/h]
index_basal_rate = data.basal_rate>(-(h_before+2)*60-1) & ...
    data.basal_rate<(h_after*60+1);
data.current_basal_rate = 1000*mean(data.basal_rate(...
    index_basal_rate),'omitnan')/60;                          %[mU/min]

data.mean_pump_infusion = data.mean_pump_infusion/data.BW;  %[mU/kg/min]
data.current_basal_rate = data.current_basal_rate/data.BW;  %[mU/kg/min]

% %% INPUT VECTOR %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%

% Remove zeros
%snack
snack_wo_0   = data.snack(data.snack>0); % [mg]
t_snack_wo_0 = data.t_snack(data.snack>0); % [min]
%bolus
bolus_wo_0   = data.pump_bolus(data.pump_bolus>0)./data.BW; % [mU/kg]
t_bolus_wo_0 = data.t_pump_bolus(data.pump_bolus>0); % [min]
%X_0, G_0, GI_0
input_X0     = 1; % representative input, then estimated in the code
t_input_X0   = data.t_span(1); % input at the first CGM datum

data.time_model_input = [0,... 
                         t_snack_wo_0',...
                         t_bolus_wo_0'+5.62,... % manually added insulin time-lag (dont add spaces between the sum!)
                         t_input_X0]; 

[data.time_model_input, index_input] = sort(data.time_model_input);
[~,index_input] = sort(index_input);

l1 = length(data.carb);
l2 = length(t_snack_wo_0);
l3 = length(t_bolus_wo_0);
l4 = length(t_input_X0);

data.model_input = zeros(4,l1+l2+l3+l4);
data.model_input(1,index_input(1:l1)) = data.carb; % [mg]
data.model_input(2,index_input(l1+1:l2+l1)) = snack_wo_0; % [mg]
data.model_input(3,index_input(l1+l2+1:l1+l2+l3)) = bolus_wo_0; % [mU/kg]
data.model_input(4,index_input(l1+l2+l3+1:l1+l2+l3+l4)) = input_X0; % dummy

time_input_diff = data.time_model_input - [data.time_model_input(2:end) 0];
double_time_input = time_input_diff == 0;

if sum(double_time_input) > 0
    
    double_time_input2 = [false double_time_input(1:end-1)]; 
    
    data.model_input(:,double_time_input) = data.model_input(:,double_time_input) +...
        data.model_input(:,double_time_input2);
    data.model_input(:,double_time_input2) = [];
    data.time_model_input(:,double_time_input2) = [];
     
end

                   
% PLOT EXTRACTED DATA %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
if flag_plot == 1
fig_num = str2double(ID(end-2:end))*100+meal_num;
figure(fig_num)

axes_lim = [-((h_before+h_before_snack)*60+15) h_after*60+15 0 inf];

ax(1)=subplot(4,1,[1 2]);
plot(X_2,Y,'kx')
hold on

plot([data.t_CGM(1) data.t_CGM(end)],[180 180],'r-.')
plot([data.t_CGM(1) data.t_CGM(end)],[70 70],'b-.')
plot(data.t_CGM,data.CGM,'bo')
plot(X_2,B(1)+B(2).*X_2,'k-')
plot(data.t_CGM(1),data.Gs_start,'m*')
plot([data.meal_time data.meal_time],[0 350],'k--')
plot(data.t_SMBG,data.SMBG,'rd')
plot(data.t_SMBG_cal,data.SMBG_cal,'vm')
for i=1:length(data.t_SMBG_cal)
    plot([data.t_SMBG_cal(i) data.t_SMBG_cal(i)],[0 420],'--m')
end

for i=1:n_cal_windows_curr
    if data.index_err_par((i-1)*3+2) % 3 = nr of err par
        color_wind = [0 0 1]; % red
    else 
        color_wind = [1 0 0]; % blue
    end
    t_w = data.t_CGM(data.cal_window(i,:)); 
    fill([t_w(1) t_w(1) t_w(end) t_w(end)],[0 420 420 0],...
        color_wind,'FaceAlpha',0.2,'LineStyle','none')
end

hold off
axis(axes_lim)
grid on
ylabel('mg/dL')
xlabel('min')
title(['Sbj ID: ',ID,...
       ' - Age: ',num2str(round(data.Age)),'yr',...
       ' - BW: ',num2str(round(data.BW)),'kg',...
       ' - meal nr.:', num2str(meal_num),...
       ' - mealtime: ',datestr(t_reference,'dd/mm HH:MM')])

ax(2)=subplot(4,1,3);
stem(data.t_pump_bolus,data.pump_bolus,'o')
axis(axes_lim)
grid on
ylabel('mU/kg')

ax(3)=subplot(4,1,4);
plot(0,data.carb,'mo',0,data.prot,'cs',0,data.fat,'kd')
if ~isempty(data.snack)
    hold on
    plot(data.t_snack,data.snack,'mx')
    hold off
    legend('carb','prot','fat','snacks')
else
    legend('carb','prot','fat')
end
axis(axes_lim)
grid on
ylabel('mg')
xlabel('min')
linkaxes(ax,'x')

if flag_pause == 1
    pause
end
end


% MODEL PARAMETERS %%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%

% FIXED parameters for T1D subject
data.V     = 1.45;     % Distribution Volume of Glucose                  % [dL/kg]
data.f     = 0.9;      % Fraction of Bioavailable of Glucose             % [ ]
data.Vi    = 0.135;    % Distribtuion Volume of Insulin                  % [L/kg]
data.tau_i = 5.62;     % Insulin time lag                                % [min]
data.ka1   = 1.34e-4;  % Insulin first flux                              % [min^-1]

% Prior for T1D subject (LOGARITHM of the parameters) =====================
        
data.mu_SI  = log(0.0009);              % SI        [min^-1 per mU/L] 
data.Sigma_SI = Inf;
data.inv_Sigma_SI = 0;
data.sqrt_inv_Sigma_SI = 0;

data.mu_abs = [-1.91851117057775;       % kabs      [min^-1]
               -3.83674081909100;       % kmax-kmin [min^-1]
               -4.74907363958266;       % kmin      [min^-1]
               -1.64648869017326;       % 1-b
               -0.52258709630791];      % b-d
data.Sigma_abs = [1.335731037	-0.38239056	    0.207522404	    -0.318718265	0.131340473;
                  -0.38239056	0.333933966	    -0.148807168	0.061205746	    -0.014851513;
                  0.207522404	-0.148807168	0.271410827	    -0.092704318	0.048776452;
                  -0.318718265	0.061205746 	-0.092704318	0.626444682	    -0.121906364;
                  0.131340473	-0.014851513	0.048776452	    -0.121906364	0.048478397];
data.inv_Sigma_abs = inv(data.Sigma_abs);
data.sqrt_inv_Sigma_abs = sqrtm(data.inv_Sigma_abs);

data.mu_p2 = -4.576;                  % p2        [min^-1]
data.Sigma_p2 = 0.06; % 25%
data.inv_Sigma_p2 = inv(data.Sigma_p2);
data.sqrt_inv_Sigma_p2 = sqrtm(data.inv_Sigma_p2);

data.mu_Gb = log(110);                % Gb        [mg/dL] 
data.Sigma_Gb = 0.01; % 10%
data.inv_Sigma_Gb = inv(data.Sigma_Gb);
data.sqrt_inv_Sigma_Gb = sqrtm(data.inv_Sigma_Gb);

data.mu_GEZI = log(0.01);             % GEZI      [dL/kg/min]
data.Sigma_GEZI = 0.06; % 25%
data.inv_Sigma_GEZI = inv(data.Sigma_GEZI);
data.sqrt_inv_Sigma_GEZI = sqrtm(data.inv_Sigma_GEZI);

data.mu_taug = 1.9;                   % tau_g     [min]
data.Sigma_taug = 0.08; % 29%
data.inv_Sigma_taug = inv(data.Sigma_taug);
data.sqrt_inv_Sigma_taug = sqrtm(data.inv_Sigma_taug);

data.mu_eta = [0; 0];                 % eta_ka2; eta_ke []
data.Sigma_eta = [0.103684	    -0.049368396;
                  -0.049368396	0.091809];
data.inv_Sigma_eta = inv(data.Sigma_eta);
data.sqrt_inv_Sigma_eta = sqrtm(data.inv_Sigma_eta);

data.mu_snack = [-1.6; -2.1];         % kabs2; kmax2 [min^-1]
data.Sigma_snack = [0.6  0.04;
                    0.04 0.2];
data.inv_Sigma_snack = inv(data.Sigma_snack);
data.sqrt_inv_Sigma_snack = sqrtm(data.inv_Sigma_snack);

% % inv_Sigma_p FIXED
% data.inv_Sigma_p = inv_Sigma_p; % inv_Sigma_p(1:end-2,1:end-2);


% Prior for error parameters ==============================================

% Prior for error law of Dexcom G5
data.mu_err = [1.9;	                % tau_g [min]   -LOG-
    1.03782452915155;	            % a0 [ ]        -normal-
    -0.00157281364489283;	        % a1 [1/day]    -normal-
    -2.80272851548176];             % b0 [mg/dL]    -normal-
data.Sigma_err = [0.161464405188785	-0.00542402767412109	-0.00118962997559344	0.228764746451147
-0.00542402767412109	0.0106861531317812	-0.00795159597340534	-0.883838860243506
-0.00118962997559344	-0.00795159597340534	0.0465334841867338	0.0151572976906906
0.228764746451147	-0.883838860243506	0.0151572976906906	132.117327864321];


data.inv_Sigma_err = inv(data.Sigma_err);
data.sqrt_inv_Sigma_err = sqrtm(data.inv_Sigma_err);



% SMBG ====================================================================

% Vettoretti et al. JDST 2017

sensor_type = 'BCN'; % 'BCN' or 'OTU2'

data.sd_smbg = NaN(length(data.SMBG),1);
switch sensor_type
    case 'BCN' % For sensor: Bayer Contour Next USB (precise)
    index_zone_1 = data.SMBG <= 115; % [mg/dL]
    index_zone_2 = data.SMBG >  115; % [mg/dL]
    
    data.sd_smbg(index_zone_1) = 5.75; % [mg/dL]
    data.sd_smbg(index_zone_2) = 0.05*data.SMBG(index_zone_2); % [mg/dL]

    case 'OTU2' % For sensor: One Touch Ultra 2 (not so precise)
    index_zone_1 = data.SMBG <= 75; % [mg/dL]
    index_zone_2 = data.SMBG >  75; % [mg/dL]
    
    data.sd_smbg(index_zone_1) = 8.50; % [mg/dL]
    data.sd_smbg(index_zone_2) = 0.10*data.SMBG(index_zone_2); % [mg/dL]

end

% CGM (autocorrelated residuals) ==========================================
% DEXCGOM G5 - Vettoretti et al. IEEE 2018 

if day < 1
    % parameters of day 1
    sigma_2_err = 7.64;  % [mg^2/dL^2]
    c1_err      = 1.27;  % [ ]
    c2_err      = -0.42; % [ ]
elseif day >=1 && day <5.5
    % parameters of day 4
    sigma_2_err = 6.51;  % [mg^2/dL^2]
    c1_err      = 1.17;  % [ ]
    c2_err      = -0.36; % [ ]
elseif day >= 5.5
    % parameters of day 7
    sigma_2_err = 6.33;  % [mg^2/dL^2]
    c1_err      = 1.10;  % [ ]
    c2_err      = -0.26; % [ ]
end

% Number of glucose samples to fit
npoints = length(data.CGM);

% Covariance matrix of the residuals
data.Sigma_res = Cov_matrix_of_AR2(sqrt(sigma_2_err),c1_err,c2_err,npoints);
data.inv_Sigma_res = inv(data.Sigma_res);
data.sqrt_inv_Sigma_res = sqrtm(data.inv_Sigma_res);

% Useful variables
data.fBWV    = data.f/(data.BW*data.V);                                    % [1/dL]
data.fBW     = data.f/data.BW;                                             % [1/kg]
data.dose25  = 2.5/data.carb;                                              % [1/mg]
data.BWVi    = data.Vi*data.BW;                                            % [L]
data.BetaBMI = 0.0865*(24.5659-data.BMI);                                  % []

end

