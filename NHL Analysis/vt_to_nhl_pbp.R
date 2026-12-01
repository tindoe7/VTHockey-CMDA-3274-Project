library(tidyverse)

players <- read_csv("players_rows.csv")
shots   <- read_csv("shots_rows.csv")
on_ice  <- read_csv("on_ice_rows.csv")
lookup  <- readRDS("xg_lookup_table.rds")

players <- players |> mutate(pbp_name = str_replace_all(str_squish(full_name), " ", "."))

# VT skaters on the ice for each shot -> home_on_1 ... home_on_5 (forwards first)
# VT skaters on the ice for each shot -> player IDs, names, and positions
skaters <- on_ice |>
  distinct(shot_id, player_id) |>
  left_join(players, by = c("player_id" = "id")) |>
  filter(position %in% c("F", "D")) |>
  arrange(shot_id, desc(position), player_id) |>
  group_by(shot_id) |>
  mutate(slot = row_number()) |>
  ungroup() |>
  select(shot_id, slot, player_id, pbp_name, position) |>
  pivot_wider(
    names_from = slot,
    values_from = c(player_id, pbp_name, position),
    names_glue = "{.value}_{slot}"
  )

pbp <- shots |>
  arrange(game_id, id) |>
  left_join(skaters, by = c("id" = "shot_id")) |>
  left_join(select(players, id, shooter = pbp_name), by = c("player_id" = "id")) |>
  left_join(select(players, id, goalie = pbp_name), by = c("goalie_id" = "id")) |>
  mutate(vt = team == "VT",
         goal = result == "goal",
         x = x_coord - 100,
         y = y_coord - 42.5) |>
  group_by(game_id, period, team) |>
  mutate(dir = ifelse(median(x) >= 0, 1, -1)) |>        # direction this team is shooting
  group_by(game_id) |>
  mutate(home_score = cumsum(vt & goal),
         away_score = cumsum(!vt & goal),
         home_final = max(home_score),
         away_final = max(away_score)) |>
  ungroup() |>
  mutate(
    x_fixed = x * dir,
    y_fixed = y * dir,
    home_skaters = rowSums(!is.na(across(starts_with("pbp_name_")))),
    away_skaters = 5,
    ev_sk = ifelse(vt, home_skaters, away_skaters),
    ot_sk = ifelse(vt, away_skaters, home_skaters)
  ) |>
  transmute(
    event_id = id,
    event_type = ifelse(goal, "GOAL", "SHOT"),
    event = ifelse(goal, "Goal", "Shot"),
    period,
    home_score, away_score,
    strength_state = paste0(ev_sk, "v", ot_sk),
    home_skaters, away_skaters,
    game_id,
    home_final, away_final,
    season = 2027,
    home_abbreviation = "VT",
    away_abbreviation = "OPP",
    event_team = ifelse(vt, "VT", "Opponent"),
    event_team_type = ifelse(vt, "home", "away"),
    secondary_type = recode(shot_type, tip = "tip-in"),
    home_on_1 = pbp_name_1,
    home_on_2 = pbp_name_2,
    home_on_3 = pbp_name_3,
    home_on_4 = pbp_name_4,
    home_on_5 = pbp_name_5,
    player_id_1, player_id_2, player_id_3, player_id_4, player_id_5,
    position_1, position_2, position_3, position_4, position_5,
    home_goalie = goalie,
    event_player_1_name = shooter,
    event_player_1_type = ifelse(goal, "Scorer", "Shooter"),
    event_player_2_name = ifelse(vt, NA, goalie),
    event_player_2_type = ifelse(vt, NA, "Goalie"),
    strength = case_when(
      ev_sk > ot_sk ~ "Power Play",
      ev_sk < ot_sk ~ "Shorthanded",
      TRUE ~ "Even"
    ),
    x, y, x_fixed, y_fixed,
    event_player_1_id = player_id,
    event_player_2_id = ifelse(vt, NA, goalie_id),
    event_team_abbr = ifelse(vt, "VT", "OPP"),
    event_goalie_name = ifelse(vt, NA, goalie),
    shot_distance = round(sqrt((89 - x_fixed)^2 + y_fixed^2), 1),
    shot_angle = round(atan2(abs(y_fixed), 89 - x_fixed) * 180 / pi, 1),
    event_goalie_id = ifelse(vt, NA, goalie_id),
    empty_net = ifelse(goal, FALSE, NA)
  )

# xG from your lookup table
pbp <- pbp |>
  mutate(shot_group = case_when(secondary_type == "wrist" ~ 0, secondary_type == "slap" ~ 1,
                                secondary_type == "snap" ~ 2, secondary_type == "backhand" ~ 3,
                                secondary_type == "tip-in" ~ 4),
         x_group = floor(abs(x) / 10) * 100,
         y_group = floor(abs(y) / 4) * 10) |>
  left_join(select(lookup, x_group, y_group, shot_group, xg = goal_percent),
            by = c("x_group", "y_group", "shot_group")) |>
  select(-shot_group, -x_group, -y_group)

# Convert shot-level data to one row per shot per VT skater
# Convert shot-level data to one row per shot per VT skater
vt_long <- pbp |>
  filter(strength_state == "5v5", !is.na(xg)) |>
  mutate(
    xgf = ifelse(event_team_abbr == "VT", xg, 0),
    xga = ifelse(event_team_abbr == "OPP", xg, 0)
  ) |>
  pivot_longer(
    cols = starts_with("home_on_"),
    names_to = "slot",
    values_to = "player_name"
  ) |>
  mutate(
    slot = as.integer(str_extract(slot, "\\d+")),
    skater_id = case_when(
      slot == 1 ~ player_id_1,
      slot == 2 ~ player_id_2,
      slot == 3 ~ player_id_3,
      slot == 4 ~ player_id_4,
      slot == 5 ~ player_id_5
    ),
    pos = case_when(
      slot == 1 ~ position_1,
      slot == 2 ~ position_2,
      slot == 3 ~ position_3,
      slot == 4 ~ position_4,
      slot == 5 ~ position_5
    )
  ) |>
  filter(!is.na(player_name), !is.na(skater_id)) |>
  select(
    game_id,
    event_id,
    event_team_abbr,
    xgf,
    xga,
    skater_id,
    player_name,
    pos
  )

write_csv(vt_long, "vt_long.csv")
