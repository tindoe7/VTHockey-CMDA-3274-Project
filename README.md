# VT Hockey Data Collection & Analytics App
 
Live game tracking and analytics for the Virginia Tech hockey team, built with R Shiny and Supabase (PostgreSQL) and hosted on shinyapps.io.
 
Several people can track a game at the same time from their phones or laptops. Everything is written to one shared database, and the stats, shot maps, and reports are built from it. Coaches and the broadcast team get a view-only version of the same app.
 
## Links
 
| Who | Link |
|---|---|
| Stat collectors (full app) | https://vthockey.shinyapps.io/vt-hockey/ |
| Coaches / broadcast (view only) | https://vthockey.shinyapps.io/vt-hockey/?mode=viewer |
 
The two links open the same deployed app. Adding `?mode=viewer` hides the data-entry tabs. You can do the same locally, for example `http://127.0.0.1:PORT/?mode=viewer`.
 
## Contents

- [NHL analysis folder](#NHL-analysis-folder)
- [The tabs](#the-tabs)
- [Game-day workflow](#game-day-workflow)
- [Entering data](#entering-data)
- [Viewing results](#viewing-results)
- [How the numbers work](#how-the-numbers-work)
- [Setup on a new machine](#setup-on-a-new-machine)
- [Database reference](#database-reference)
- [Deploying to shinyapps.io](#deploying-to-shinyappsio)
- [Reports](#reports)
- [Project structure](#project-structure)
- [Developer notes](#developer-notes)
- [Maintenance](#maintenance)
- [Troubleshooting](#troubleshooting)
- [Known limitations](#known-limitations)
- [Security](#security)

## NHL analysis folder

This folder in the git contains all our code for the line optimization model
for the New York Islanders, the original code used to transform the
Virginia Tech data into the NHL style play by play data for the model, and the
code that runs the Virginia Tech line optimization model before it was
integrated in the app. It also contains all necessary data files to run
the code.


## The tabs
 
| Tab | Collector link | Viewer link | Purpose |
|---|---|---|---|
| Setup | yes | | Enter your name, pick or create the game, start collecting |
| Faceoffs | yes | | Record faceoffs (VT player, win/loss, zone) |
| Turnovers | yes | | Record takeaways and giveaways |
| Shots | yes | | Record shots and goals, click the rink for location |
| On Ice | yes | | Set who is on the ice (shared with everyone on the game) |
| Penalties | yes | | Record penalties and penalty minutes |
| Summary | yes | yes | Scoreboard, team stats, shot map, play-by-play, player and goalie tables |
| Players | yes | yes | Individual skater and goalie profiles |
| Schedule | yes | yes | Season schedule, results, and report generation |
 
In viewer mode the Summary tab shows a **Select Game** dropdown, since viewers never go through Setup.
 
## Game-day workflow
 
1. **Before the game:** on Setup, create the game (date, opponent, location, season). Check that the roster is correct (see [Roster](#roster)).
2. **Each collector:** go to Setup, enter your name, pick the game, and click **Start Collecting Data**. Your name is saved on every record you enter.
3. **One person runs On Ice.** They set the starting line and update it at every line change. Everyone else just enters events.
4. **During the game,** enter events as they happen using the period and the game clock.
5. **After the game,** review the Summary and Players tabs, then generate a Game Report from the Schedule tab.
A typical split of roles: one person on faceoffs and turnovers, one or two on shots and goals, one on On Ice, one on penalties.
 
## Entering data
 
Period choices come from `PERIOD_CHOICES` in `global.R`. Time fields are free text (`MM:SS`).
 
### Shots (and goals)
 
- Choose period, time, team shooting (VT or Opponent), the VT player (VT shots only), shot type, and result.
- **Shot types:** wrist, slap, backhand, snap, tip-in, other.
- **Results:** on goal (save), goal, missed net, blocked.
- **Click the rink** to record the location. A gold crosshair marks the click, and **Clear location click** removes it. Location is optional, but a shot with no location gets no xG and no map dot.
- **Opponent shot + Blocked** shows a **Blocked By** dropdown. The VT player chosen is credited with a blocked shot.
- **Result = Goal** shows goal details: situation (even strength, power play, short handed, penalty shot), empty net, and primary and secondary assists (VT goals only). Submitting creates the goal record automatically.
- The rink on the right shows only the current period's shots and flips to the direction VT is attacking that period.
- Every shot also records the current on-ice line and the goalie.
- **Undo Last** deletes the entry you most recently submitted on that tab.
### On Ice
 
- Type **jersey numbers**, not names. The player's name appears under each box.
- There is one goalie box and up to **six** skater boxes. Leave skater boxes empty when fewer than five are on the ice (penalty kill, four on four), and **clear the goalie box when the goalie is pulled**.
- Click **Set Line**. The line is saved to a shared table (`current_line`), and every collector's session picks it up within about 4 seconds. Other collectors' number boxes do not change, but the on-ice banner does.
- Each shot picks up the current line. That is what drives +/-, xG+/-, games played, goalie attribution, and the line analysis.
### Faceoffs and turnovers
 
- **Faceoffs** are recorded from VT's perspective: the VT player taking the draw, win or loss, and zone. The opponent's faceoff % is calculated as 100 minus VT's.
- **Turnovers** are takeaways and giveaways by VT players, with the zone.
### Penalties
 
- Choose the team penalized, the VT player (VT penalties only), and the penalty. The minutes fill in automatically and can be edited.
- The penalty list follows the NCAA rulebook that the ACHA adopts. It is grouped into physical fouls, restraining fouls, stick fouls, other fouls, team penalties, and discipline.
- **Default minutes:** 2 for most penalties, 5 for fighting, 10 for a misconduct, 0 for a game misconduct (an ejection with no time under the rulebook), and 5 for a disqualification. Change the number if your scorekeeping differs.
- **Too Many Players on Ice** and **Bench Minor** are team penalties. They count toward team penalty minutes but not any player's PIM.
- If a referee assesses two penalties on one play (for example a minor and a misconduct), enter two.
- Penalties record no period or clock time.
## Viewing results
 
### Summary
 
- Scoreboard, built from the goals table.
- **Period filter:** All Periods or a single period. In All Periods the shot map shows every shot as if VT attacks left. A single period shows the real orientation.
- **Team Stats:** shots, high-danger shots, takeaways and giveaways (VT only), faceoff %, save %, penalty minutes.
- **Tables:** Play-by-Play (every event in the order entered), Player Stats, Goalie Stats.
- Refreshes automatically every 30 seconds, or click **Refresh Data**.
### Players
 
- **Game** filter (Full Season or one game), skater or goalie, and the player.
- **Skaters:** stat cards, percentile rankings against teammates (stats where lower is better are inverted), a personal shot map, advanced metrics, a game-by-game +/- and xG+/- trend, and **Best Linemates**.
- **Goalies:** stat cards, a shot map of shots against (saves and goals only), advanced metrics, and a game-by-game GA vs xGA trend.
- Personal shot maps are oriented the same way for everyone: skater shots shoot left, and goalie shots against come in from the right.
- This tab loads its data when the page opens and refreshes after your own submissions. Reload the page to pick up other people's entries.
### Schedule
 
- Upcoming games and results, with scores and opponent logos.
- **Full Season Report** and a **Game Report** button on each played game. See [Reports](#reports).
## How the numbers work
 
### Rink coordinates and direction
 
The rink is 200 ft by 85 ft (x from 0 to 200, y from 0 to 85). Clicks are stored exactly as clicked.
 
VT attacks **left in periods 1 and 3 and right in period 2**. Overtime and shootout continue the alternation (`HOCKEY_PERIOD_ORDER` in `R/analytics.R`). Every calculation first rotates each shot into one standard frame, with VT attacking right and the net at x = 189, y = 42.5 (`to_canonical_xy()`). Maps use `to_display_xy()` to put shots on one side. Opponent shots are mirrored so they are evaluated against VT's net.
 
### Expected goals (xG)
 
- xG comes from a lookup table built from NHL play-by-play data (`fastRhockey`), stored in `R/xg_lookup_table.rds`.
- Shots are binned by distance from center ice (10 ft bands), lateral offset (4 ft bands), and shot type (wrist, slap, snap, backhand, tip-in; "other" is treated as wrist).
- Bins with fewer than 15 shots fall back to a hand-tuned logistic model (`calc_xg()`) based on distance, angle, and shot type.
- To rebuild the table, re-run the table-building code in `Data_Analysis/hockey_xg.qmd`. Save the result with a full path, because that file runs from `Data_Analysis/`, not the project root.
### Danger zones
 
- **High danger:** the crease area, or within 25 ft of the net and no more than 45 degrees off center.
- **Medium danger:** within 40 ft of the net and between the faceoff dots.
- **Low danger:** everything else.
- The shaded areas on the maps mark both ends of the rink.
### Skater stats
 
- **xG and G - xG** (goals above expected), xG per game, and average xG per shot.
- **+/-** is VT goals minus opponent goals while the player is on the ice. **xG+/-** is the same with xG.
- **Games played** is the number of distinct games where the player appears in an on-ice record. Per-game stats divide by it.
- **Danger zone shots** by zone, with shooting % from each zone.
- **Power play and short handed** goals and points come from the situation chosen on the goal form.
- **Takeaways, giveaways, faceoff record, blocked shots,** and **PIM** (penalty minutes, with penalties taken).
### Goalie stats
 
- Shots against, saves, goals against, and **SV%**, overall and by danger zone.
- **xGA** is the sum of xG on shots against. **GSAx** is xGA minus goals against.
- **GAA** is goals against per game played. **xGAA** is xGA per game played. Time on ice is not tracked.
- A shot only counts toward a goalie if the goalie's jersey number was set on On Ice when the shot was entered.
### Line analysis
 
The line logic lives in `R/lines.R`. It feeds the report's Line Optimization section and the Players tab's Best Linemates card.
 
- Only shots with **exactly five VT skaters** on the ice are used, and only shots that have an xG value.
- A **unit** is a forward trio (three forwards, with two defensemen on the ice) or a defense pair. Rates are **per 100 shot events** (for and against), because time on ice is not tracked. **Net/100** is xGF/100 minus xGA/100.
- The report builds three lineups of four forward lines and three defense pairs, using no player twice: **Best Overall** (highest net xG), **Offense-Maximized** (highest xGF), and **Defense-Maximized** (lowest xGA). The best unit gets the heaviest slot (forwards 35/30/20/15%, defense 45/35/20%). If there is not enough data to fill every slot, it shows as many units as it can.
- A unit must have at least `LINE_MIN_EVENTS` shot events and `LINE_MIN_GAMES` games to be considered. Both are set at the top of `R/lines.R` (currently 2 and 1). **Raise them as the season fills in.**
- **Best Linemates** on the Players tab lists a player's same-position partners ranked by net per 100. Forwards also see the best forward line they have played on.
- A power play with five VT skaters counts as five-skater play, so power play units can look better than they are at even strength. Penalties are not recorded with times, so these shots cannot be screened out.
## Setup on a new machine
 
### Requirements
 
- **R 4.4 or newer.** The code uses the base `%||%` operator.
- RStudio.
- **Quarto** (https://quarto.org) if you want to generate reports locally.
- Access to the Supabase project and this GitHub repository.
### Packages
 
```r
# The app
install.packages(c("shiny", "bslib", "shinyjs", "DT", "dplyr", "tidyr",
                   "tibble", "ggplot2", "httr2", "jsonlite"))
 
# Reports
install.packages(c("quarto", "gt", "ggrepel", "stringr"))
 
# Deploying
install.packages("rsconnect")
 
# Only needed to rebuild the xG lookup table
install.packages(c("fastRhockey", "tidyverse"))
```
 
### Credentials
 
The app reads two environment variables from a file named `.Renviron` in the project root:
 
```
SUPABASE_URL=https://your-project.supabase.co
SUPABASE_ANON_KEY=your-anon-key
```
 
Rules for the file: one variable per line, no quotes, no spaces around `=`, and a blank line at the end. The team's `.Renviron` is committed to this private repository, so after cloning there is nothing else to set up. Restart R after editing it. The deployed app uses the same file, which gets uploaded with the app.
 
`global.R` also looks for an optional `.env` file with the same two variables. If you see a ".env file not found" warning, it is harmless as long as `.Renviron` is present.
 
### Database
 
To create the database from scratch:
 
1. Create a Supabase project, then open **SQL Editor**.
2. Run the scripts in `setup/`, starting with `schema.sql`.
3. Run the SQL below for the tables added after those scripts. When Supabase asks about Row Level Security, choose **Run without RLS**, which matches every other table in this app. See [Security](#security).
```sql
-- Who blocked an opponent shot
alter table shots add column if not exists blocked_by_player_id bigint references players(id);
 
-- The shared on-ice line (one row per game)
create table if not exists current_line (
  game_id        bigint primary key references games(id),
  goalie_jersey  text,
  jersey_1       text,
  jersey_2       text,
  jersey_3       text,
  jersey_4       text,
  jersey_5       text,
  jersey_6       text,
  updated_by     text,
  updated_at     timestamptz default now()
);
grant select, insert, update, delete on current_line to anon, authenticated;
 
-- Penalties
create table if not exists penalties (
  id             bigint generated always as identity primary key,
  game_id        bigint references games(id) not null,
  period         text,
  game_time      text,
  team           text not null,                 -- 'VT' or 'opponent'
  player_id      bigint references players(id), -- empty for opponent and team penalties
  infraction     text not null,
  minutes        integer not null default 2,
  collector_name text,
  created_at     timestamptz default now()
);
grant select, insert, update, delete on penalties to anon, authenticated;
```
 
The `grant` lines matter. Tables created with SQL do not always give the app's `anon` key permission to write to them.
 
### Roster
 
Edit the `players` table in the Supabase Table Editor:
 
| Column | Notes |
|---|---|
| `jersey_num` | Jersey number |
| `full_name` | Name shown across the app |
| `position` | Exactly `F`, `D`, or `G` |
| `active` | Only players with `active = true` are loaded |
 
Line analysis uses only `F` and `D` players, and goalie stats use `G`. A skater or goalie with the wrong position will be missing from those views.
 
### Opponent logos
 
Put an image URL in the `opponent_logo_url` column of the `games` table, or save an image in `www/logos/` and enter `logos/filename.png`. Without a logo, the app shows the opponent's initials.
 
### Run the app
 
Open `VTHockey-master.Rproj` in RStudio, then:
 
```r
shiny::runApp()
```
 
## Database reference
 
Columns the app reads and writes. If something is missing in a new database, compare it against this list.
 
| Table | Columns |
|---|---|
| `games` | `id`, `game_date`, `opponent`, `location` (home/away/neutral), `season`, `opponent_logo_url` |
| `players` | `id`, `jersey_num`, `full_name`, `position`, `active` |
| `shots` | `id`, `game_id`, `period`, `game_time`, `player_id`, `goalie_id`, `shot_type`, `result` (save/goal/missed/blocked), `team` (VT/opponent), `x_coord`, `y_coord`, `blocked_by_player_id`, `collector_name`, `created_at` |
| `goals` | `id`, `game_id`, `shot_id`, `period`, `game_time`, `situation`, `empty_net`, `team`, `scorer_id`, `assist1_id`, `assist2_id`, `collector_name`, `created_at` |
| `faceoffs` | `id`, `game_id`, `period`, `game_time`, `player_id`, `result` (win/loss), `zone`, `collector_name`, `created_at` |
| `turnovers` | `id`, `game_id`, `period`, `game_time`, `player_id`, `type` (takeaway/giveaway), `zone`, `collector_name`, `created_at` |
| `on_ice` | `id`, `game_id`, `shot_id`, `period`, `game_time`, `player_id`, `team`, `collector_name`, `created_at` |
| `penalties` | `id`, `game_id`, `period`, `game_time`, `team`, `player_id`, `infraction`, `minutes`, `collector_name`, `created_at` |
| `current_line` | `game_id`, `goalie_jersey`, `jersey_1` to `jersey_6`, `updated_by`, `updated_at` |
 
The Supabase project may also contain a leftover `hits` table. The app does not use it.
 
## Deploying to shinyapps.io
 
One-time setup, with the token and secret from your shinyapps.io dashboard under Account, then Tokens:
 
```r
rsconnect::setAccountInfo(name = "your-account", token = "...", secret = "...")
```
 
Deploy from the **R Console** (not the Terminal tab), with the project root as the working directory and all edited files saved:
 
```r
rsconnect::deployApp(appName = "vt-hockey")
```
 
Notes:
 
- The hosted app does **not** update by itself. It changes only when you redeploy, so local changes and the live link drift apart until you do.
- The deploy uploads `.Renviron`, so the hosted app connects to the same database as local runs. Data entered locally and on the hosted link lands in the same place.
- Running the app locally does not use any shinyapps.io hours. The free plan has a monthly cap on active hours (25 at the time of writing), and the app stays "active" for a while after the last person disconnects.
- Every collector and viewer shares the one deployed app. Five people connected at once count as one active hour per hour.
## Reports
 
Reports are built with Quarto from `Data_Analysis/vt_hockey_analysis.qmd`.
 
- On the Schedule tab, click **Full Season Report**, or **Game Report** on a played game. Rendering takes about 20 to 40 seconds, then a download button appears. The HTML file is also saved in `Data_Analysis/`.
- Contents: team scoring and shot quality, shot results, danger zones, faceoffs, a skater table, faceoff and turnover leaders, penalties, goalie stats and shot maps, shot maps for both teams, xG charts, a goals vs xG finishing chart, on-ice goals, line optimization, and a game-by-game table.
- In a single-game report, games played and the per-game and average stats (xG/G, GAA, xGAA) use the whole season. The other stats are for that game.
- The report is a separate R session. It does not load `global.R`, so it sources the files in `R/` and defines the brand colors itself in its `setup` chunk.
- To render by hand:
```r
quarto::quarto_render("Data_Analysis/vt_hockey_analysis.qmd",
                      execute_params = list(game_id = 3, game_label = "Game name"))
```
 
Use `game_id = NULL` for the full season.
 
## Project structure
 
```
VTHockey-master/
├── global.R                 Loads packages, sources R/ files, theme, constants
├── ui.R                     Layout; collector_tabs vs shared_tabs, chosen by ?mode=
├── server.R                 All reactive logic and database writes
├── .Renviron                Supabase credentials (private repo only)
├── R/
│   ├── supabase.R           Database helpers (select, insert, upsert, delete)
│   ├── analytics.R          xG model, stats, orientation helpers, penalty lists
│   ├── rink_plot.R          Draws the rink and shot maps
│   ├── lines.R              Line optimization and linemate analysis
│   └── xg_lookup_table.rds  NHL-based xG lookup table
├── Data_Analysis/
│   ├── vt_hockey_analysis.qmd   The report
│   └── hockey_xg.qmd            Builds the xG lookup table
├── www/                     Logo, custom.css, opponent logos
└── setup/                   SQL scripts
```
 
## Developer notes
 
- **Restart R after editing any file in `R/`.** They are loaded once at startup, and refreshing the browser will not pick up changes.
- **Source order matters.** `analytics.R` must load before `rink_plot.R`, because the danger-zone grid is built when `rink_plot.R` loads. The order is `supabase.R`, `analytics.R`, `rink_plot.R`, `lines.R`. Keep the same order in `global.R` and in the report's `setup` chunk. A new file in `R/` needs a `source()` line in both.
- **Database helpers** in `R/supabase.R`: `sb_select()` always returns a data frame (empty if there are no rows or an error), plus `sb_insert()`, `sb_insert_many()`, `sb_upsert()`, and `sb_delete()`.
- **Data cache:** `analytics_data()` in `server.R` holds season-wide copies of the tables. It loads at startup and is refreshed after submissions by `refresh_analytics_partial()`, which reloads only the tables that submission could have changed. The Summary tab fetches the selected game separately.
- **Modes:** `ui` is a function that reads `?mode=` from the URL. To add a collector-only tab, put it in `collector_tabs`. To make it visible in both modes, put it in `shared_tabs`.
- **Adding a table:** create it in SQL (with the `grant` line), add it to `load_analytics()` and `refresh_analytics_partial()`, add it to the Summary data if the Summary tab shows it, add it to the report's `load-data` chunk, then redeploy.
## Maintenance
 
To clear everything logged for a game (for example after test data), keep the game itself and delete in this order, since `goals` and `on_ice` reference shots:
 
```sql
delete from goals        where game_id = 3;
delete from on_ice       where game_id = 3;
delete from penalties    where game_id = 3;
delete from shots        where game_id = 3;
delete from faceoffs     where game_id = 3;
delete from turnovers    where game_id = 3;
delete from current_line where game_id = 3;
```
 
To remove a single shot and everything attached to it:
 
```sql
delete from goals  where shot_id = 70;
delete from on_ice where shot_id = 70;
delete from shots  where id = 70;
```
 
### Working with Git
 
- `.Renviron` is committed on purpose, so teammates can pull and run. The repository must stay **private**.
- Do not commit `rsconnect/`, `.RData`, `.RDataTmp`, or `.Rhistory`. Add them to `.gitignore`.
## Troubleshooting
 
| Problem | Fix |
|---|---|
| "Cannot reach Supabase" on Setup | Check `.Renviron`, your internet connection, and whether the project is paused. Free Supabase projects pause after a period of inactivity, so after a long break open the Supabase dashboard and restore the project. |
| Players tab stuck on "Loading season data" | The data did not load. In the local R console look for `load_analytics FAILED` or `Supabase select error`, which names the failing table. |
| A change does not show on the hosted link | Redeploy, then hard-refresh the browser (Ctrl+Shift+R). |
| Local app ignores an edit in `R/` | Restart R. |
| Another collector's line change is missing | Both people must have started the same game. Wait about 5 seconds, and confirm the hosted app has been redeployed since the feature was added. |
| A new feature errors or its tab is empty | Run the SQL from [Database](#database) and check the table's `grant` line. |
| A game shows as Upcoming while you are entering data | Check its date on the `games` table. A future date is treated as upcoming. |
| Shot map clicks do nothing | Click inside the light blue rink. Clicks on the white border are ignored. |
| A report fails | The Schedule tab shows the R error. The usual causes are Quarto not being installed, or a name defined in `global.R` but missing from the report's `setup` chunk. |
| No xG or no map dot for a shot | The shot was entered without a rink click. |
 
## Known limitations
 
- Time on ice is not tracked, so line stats are per 100 shot events, and GAA is per game rather than per 60 minutes.
- Takeaways, giveaways, and faceoffs are recorded for VT players only. Opponent values in Team Stats show a dash, except faceoff %.
- Penalties have no clock time, so power play time is unknown and shots cannot be labeled by game state. Penalties also do not follow the Summary period filter, so they appear only under All Periods.
- Games played comes from on-ice records. A player who dressed but was never on the ice for a logged shot is not counted.
- A goalie is attached to a shot only if the goalie's jersey was set on the On Ice tab.
- Hits are not tracked.
- The Players tab does not auto-refresh when other people enter data. Reload the page.
## Security
 
- The app connects with Supabase's public `anon` key, and no table has Row Level Security enabled. **Anyone who has the key can read and write the database.** Treat `.Renviron` accordingly: keep the GitHub repository private, and share it only with people who should have access to the data.
- If someone leaves the team or the key is exposed, rotate the key in Supabase (Project Settings, then API), update `.Renviron`, and redeploy.
## Credits
 
- NHL play-by-play data comes through the `fastRhockey` package from sportsdataverse.
- The penalty list follows the NCAA ice hockey rulebook that the ACHA adopts.