*==============================================================================
* BUSS975 -- Staggered difference-in-differences
*   Part 1: the ten-step checklist on a simulated panel
*     1,000 firms, 10 periods, treatment starting in period 4, 6 or 8.
*     Larger and urban firms are treated more often, and their outcomes grow faster.
*     So parallel trends fails without covariates and holds with them.
*   Part 2: the note's three-group example, every estimator
*
* Needs (Part 1): csdid 2.0, panelview, honestdid, coefplot.
*   net install csdid, from("https://raw.githubusercontent.com/pedrohcgs/csdid-stata/main") replace
*   ssc install panelview    (also: ssc install sencode, ssc install labutil)
*   ssc install honestdid
*   ssc install coefplot
* Needs (Part 2): reghdfe, eventstudyinteract, avar, twowayfeweights,
*   did_multiplegt_old, did_multiplegt_dyn, gtools, did_imputation. All: ssc install <name>
* To save the graphs, type   global figs "a folder"   before running this file.
*==============================================================================
clear all
capture log close
set seed 975

*---------------------------------------------------------------- 0. the data
set obs 1000
gen id = _n
gen x1 = rnormal()                                  // size, in standard deviations
gen x2 = runiform() < 0.4                           // urban
gen u  = 0.8 * x1 + 1.0 * x2 + rlogistic()          // who is treated, and how early
gen first = 0                                       // 0 = never treated
replace first = 8 if u > 0.3
replace first = 6 if u > 1.2
replace first = 4 if u > 2.2
replace first = 1 if u > 4.5                        // treated from the first period
gen a = rnormal(0, 2) + 2 * x2                      // firm effect

expand 10
bysort id: gen t = _n
gen D = first > 0 & t >= first                      // treated now

* Untreated outcome: the trend depends on x1 and x2
gen y0 = a + 0.5 * t + 0.3 * x1 * t + 0.4 * x2 * t + rnormal()

* Effects: they grow for the early groups, and differ across groups
gen k = t - first if first > 0                      // periods since treatment
gen eff = 0
replace eff = 2 + 1.0 * k if inlist(first, 1, 4) & D
replace eff = 1 + 0.5 * k if first == 6 & D
replace eff = 1           if first == 8 & D
gen y = y0 + eff

* An outcome with the same trends and no effect, for Step 9
gen placebo_y = a + 0.5 * t + 0.3 * x1 * t + 0.4 * x2 * t + rnormal()

*---------------------------------------------------------------- Step 1. the target
* The average effect on treated firm-periods, and by period since treatment.
* Only a simulation lets you see these.
summarize eff if D & first > 1                           // truth: 3.09
tabstat eff if D & first > 1, by(k) statistics(mean n)   // 1.31 1.77 2.24 3.73 4.47 7 8

*---------------------------------------------------------------- Step 2. count the groups
egen one = tag(id)                                  // marks one row for each firm
tabulate first if one                               // 470 never, 28 always, 154, 160, 188
summarize t, meanonly
drop if first > 0 & first <= r(min)                 // always treated: no untreated period

*---------------------------------------------------------------- Step 3. plot the rollout
panelview y D, i(id) t(t) type(treat) bytiming displayall ylabel(none) ytitle("firms") xtitle("period")
if "$figs" != "" graph export "$figs/step3_rollout.png", replace width(1600)

*---------------------------------------------------------------- Step 4. the control group
* No covariates yet. Both are too high (truth 3.09): larger firms grow faster anyway.
csdid y, ivar(id) time(t) gvar(first)               // not yet treated (the default)
estat simple                                        // 4.12
csdid y, ivar(id) time(t) gvar(first) nevertreated  // never treated only
estat simple                                        // 4.18

*---------------------------------------------------------------- Step 5. covariates
csdid y x1 x2, ivar(id) time(t) gvar(first) method(dr)
estat simple                                        // 3.08

*---------------------------------------------------------------- Step 6. balance
gen ever = (first > 0)
foreach x in x1 x2 {
    quietly summarize `x' if ever == 1 & one
    local m1 = r(mean)
    local v1 = r(Var)
    quietly summarize `x' if ever == 0 & one
    display "`x': " (`m1' - r(mean)) / sqrt((`v1' + r(Var)) / 2)
}                                                   // x1: 0.76   x2: 0.48   (both above 0.25)
logit ever x1 x2 if one
predict p if one
summarize p if ever == 0, detail                    // largest: 0.93
count if p > 0.995 & ever == 0 & one                // 0: nothing to trim

*---------------------------------------------------------------- Step 7. look at the outcome
panelview y D, i(id) t(t) type(outcome) bycohort
if "$figs" != "" graph export "$figs/step7_outcome.png", replace width(1600)

*---------------------------------------------------------------- Step 8. estimate
* Without covariates: parallel trends fails. Pre-test p = 0.000;
* the coefficients before treatment run from -1.22 up to -0.23.
csdid y, ivar(id) time(t) gvar(first) rseed(975)
estat event

* With covariates: the estimate to report. Pre-test p = 0.58.
csdid y x1 x2, ivar(id) time(t) gvar(first) method(dr) rseed(975)
estat simple                                        // 3.08 (truth 3.09)
estat event                 // 1.39 1.78 2.13 3.70 4.34 7.17 8.07
                            // truth: 1.31 1.77 2.24 3.73 4.47 7 8
csdid_plot
if "$figs" != "" graph export "$figs/step8_event.png", replace width(1600)

*---------------------------------------------------------------- Step 9. try to break it
* 9a. An outcome that should not move
csdid placebo_y x1 x2, ivar(id) time(t) gvar(first) method(dr) rseed(975)
estat simple                                        // 0.02 (s.e. 0.07)
estat event

* 9b. Bounds (Section 10 of the note)
* estat event, post leaves the event study in e(b) and e(V), in this order:
*   entries 1-6: periods -7 to -2;  entry 7: period -1 (the baseline, zero);
*   entries 8-14: periods 0 to 6;   entry 15: the average after treatment.
csdid y x1 x2, ivar(id) time(t) gvar(first) method(dr) rseed(975)
estat event, post
matrix list e(b)

* Relative magnitudes, for the first period after treatment (the default)
honestdid, pre(1/6) post(8/14) mvec(0(0.5)2)        // M = 2: 0.45 to 2.32
honestdid, cached coefplot xtitle(M) ytitle(95% robust range)
if "$figs" != "" graph export "$figs/step9_bounds.png", replace width(1600)

* The same for the last period, 6 periods after treatment
matrix l6 = (0 \ 0 \ 0 \ 0 \ 0 \ 0 \ 1)
honestdid, pre(1/6) post(8/14) mvec(0(0.5)2) l_vec(l6)     // M = 2: 1.64 to 14.50

* Smoothness, first period after treatment
honestdid, pre(1/6) post(8/14) mvec(0(0.1)0.5) delta(sd)   // M = 0.5: 0.68 to 2.12

*==============================================================================
* Part 2: the note's three-group example, every estimator
*   E treated from period 2, L from period 4, N never. Five periods.
*   Effects: E 2, 4, 6, 8.  L 1, 1.  Average 3.67.
*   50 firms a group and a little noise, so that standard errors exist.
*   The comments give the note's hand results; the commands reproduce them to 0.01.
*==============================================================================
clear
set seed 975
set obs 150
gen id = _n
gen g = ceil(_n / 50)                               // 1 = E, 2 = L, 3 = N
expand 5
bysort id: gen t = _n
gen first = cond(g == 1, 2, cond(g == 2, 4, 0))     // 0 = never treated
gen D = first > 0 & t >= first
gen eff = cond(g == 1, 2 * (t - 1), 1) * D
gen y = 10 * g + t + eff + rnormal(0, 0.05)         // untreated outcome rises by 1 a period
gen cohort = first if first > 0                     // missing for never treated
gen never = (first == 0)
gen rel = t - first if first > 0                    // periods since treatment

*---------------------------------------------------------------- TWFE (Section 3)
reghdfe y D, absorb(id t) cluster(id)               // 1.25

*---------------------------------------------------------------- Callaway and Sant'Anna (Section 4)
csdid y, ivar(id) time(t) gvar(first)               // the six ATT(g,t) of Table 3
estat simple                                        // 3.67
estat group                                         // E: 5   L: 1
estat event                                         // 0 0 | 1.5 2.5 6 8
csdid_stats, type(dynamic) balance(1)               // balanced: 1.5 2.5
csdid y, ivar(id) time(t) gvar(first) nevertreated  // never-treated controls only
estat event                                         // must equal Sun and Abraham below

*---------------------------------------------------------------- Sun and Abraham (Section 5)
forvalues k = 3(-1)2 {
    gen lead`k' = (rel == -`k')                     // before treatment; -1 is left out
}
forvalues k = 0/3 {
    gen lag`k' = (rel == `k')                       // after treatment
}
reghdfe y lead* lag*, absorb(id t) cluster(id)      // TWFE event study (Table 5):
                                                    // 1.11 0.95 | 1.67 2.55 5.40 7.84
eventstudyinteract y lead* lag*, cohort(cohort) control_cohort(never) ///
    absorb(i.id i.t) vce(cluster id)                // 0 0 | 1.5 2.5 6 8
matrix list e(b_interact)                           // E: 2 4 6 8   L: 0 0 | 1 1

*---------------------------------------------------------------- de Chaisemartin and D'Haultfoeuille (Section 6)
twowayfeweights y id t D, type(feTR)                // one third of the weights negative,
                                                    // summing to -2/16 = -0.125
did_multiplegt_old y id t D, breps(50) cluster(id)  // DID_M = 1.5
did_multiplegt_dyn y id t D, effects(4) placebo(2) cluster(id) graph_off
                                                    // 1.5 2.5 6 8; average 3.67

*---------------------------------------------------------------- Imputation (Section 7)
did_imputation y id t cohort, autosample minn(0)    // 3.67
did_imputation y id t cohort, horizons(0/3) pretrends(2) autosample minn(0)
                                                    // 1.5 2.5 6 8
