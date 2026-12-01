# ==============================================================================
# NYI deployment recommendation tables (5v5, shot-by-skater)
# ==============================================================================
#
# What this script does
#   Part A  Pulls 2025-26 play-by-play, keeps 5v5 shot attempts for the team,
#           and reshapes them into one row per shot per skater on the ice.
#   Part B  Uses that prepared data to build forward-trio and defense-pair
#           reports, a shortlist of deployment options, and together/apart
#           comparisons for specific partnerships.
#
# How to read the numbers
#   - All rates are per 100 retained attempts by either team.
#   - These are descriptive deployment options. Teammate and matchup effects
#     are still baked into every number.
#   - "Leave-one-game-out" (loo_*) ranges show how much a result moves when any
#     single game is removed. They measure sensitivity; they are NOT confidence
#     intervals.
#
# How to run it
#   Run top to bottom. Part A only needs to be re-run when the play-by-play or
#   the crosswalk changes. Once nyi_long.rds exists, you can start at Part B.
# ==============================================================================


# ------------------------------------------------------------------------------
# Setup
# ------------------------------------------------------------------------------

library(fastRhockey)
library(dplyr)
library(tidyr)

TEAM           <- "NYI"
SEASON         <- 2026
CROSSWALK_FILE <- "nyi_player_crosswalk_2025_26.csv"
DATA_FILE      <- "nyi_long.rds"

# Shortlist display floors. These only affect which units appear in the
# shortlists; they are not confidence thresholds. The full reports keep
# every observed unit.
MIN_EVENTS <- 50L
MIN_GAMES  <- 10L


# ==============================================================================
# PART A: Prepare the shot-by-skater data
# ==============================================================================

# A1. Load play-by-play and the player crosswalk -------------------------------

pbp <- load_nhl_pbp(seasons = SEASON)

# The crosswalk maps NHL player IDs to names and a simple F/D position.
player_crosswalk <- read.csv(CROSSWALK_FILE) %>%
  transmute(
    skater_id   = as.integer(nhl_player_id),
    player_name = full_name,
    pos         = toupper(trimws(position))
  )


# A2. Keep the team's games and usable 5v5 shot attempts ----------------------

team_shots <- pbp %>%
  filter(
    home_abbr == TEAM | away_abbr == TEAM,
    event_type %in% c("SHOT", "MISSED_SHOT", "GOAL"),
    strength_state == "5v5",
    !is.na(event_team_abbr),
    is.finite(xg)
  )

# The on-ice player ID columns (home_on_1_id, home_on_2_id, ...)
home_on_cols <- grep("^home_on_[0-9]+_id$", names(team_shots), value = TRUE)
away_on_cols <- grep("^away_on_[0-9]+_id$", names(team_shots), value = TRUE)

stopifnot(length(home_on_cols) > 0L, length(away_on_cols) > 0L)


# A3. Identify the team's five skaters and assign xGF / xGA -------------------
# For each shot we take the team's on-ice players (home or away side), drop the
# goalie, and keep the shot only if exactly five skaters remain. The lineup is
# stored as a sorted, underscore-joined string of player IDs.
#   xgf = the shot's xG if our team took it, otherwise 0
#   xga = the shot's xG if the opponent took it, otherwise 0

lineup_shots <- team_shots %>%
  rowwise() %>%
  mutate(
    lineup = {
      if (home_abbr == TEAM) {
        ids       <- c_across(all_of(home_on_cols))
        goalie_id <- home_goalie_id
      } else {
        ids       <- c_across(all_of(away_on_cols))
        goalie_id <- away_goalie_id
      }

      skaters <- setdiff(ids[!is.na(ids)], goalie_id)

      if (length(skaters) == 5L) {
        paste(sort(skaters), collapse = "_")
      } else {
        NA_character_
      }
    },
    xgf = if_else(event_team_abbr == TEAM, xg, 0),
    xga = if_else(event_team_abbr == TEAM, 0, xg)
  ) %>%
  ungroup()

message(
  "Shots excluded for incomplete lineups: ",
  sum(is.na(lineup_shots$lineup))
)


# A4. Expand to one row per shot per skater, then attach names/positions ------

team_long <- lineup_shots %>%
  filter(!is.na(lineup)) %>%
  select(game_id, event_id, lineup, event_team_abbr, xgf, xga) %>%
  mutate(skater_id = lineup) %>%
  tidyr::separate_longer_delim(skater_id, delim = "_") %>%
  mutate(skater_id = as.integer(skater_id)) %>%
  left_join(
    player_crosswalk,
    by = "skater_id",
    relationship = "many-to-one"
  )

# Every skater needs a name and an F or D position before we go further.
missing_players <- team_long %>%
  filter(is.na(player_name) | !pos %in% c("F", "D")) %>%
  distinct(skater_id, player_name, pos)

if (nrow(missing_players) > 0L) {
  print(missing_players)
  stop("Complete the player crosswalk before continuing.")
}


# A5. Save the prepared data --------------------------------------------------

nyi_long <- team_long
View(nyi_long)

saveRDS(nyi_long, DATA_FILE)


# ==============================================================================
# PART B: Build the recommendation tables
# ==============================================================================

# B1. Load the prepared data and run sanity checks ----------------------------

nyi_long <- readRDS(DATA_FILE)

required <- c("game_id", "event_id", "skater_id", "player_name", "pos", "xgf", "xga")
stopifnot(all(required %in% names(nyi_long)), nrow(nyi_long) > 0L)

# No missing values, no negative or infinite xG, and only F/D positions.
stopifnot(
  !anyNA(nyi_long[required]),
  all(is.finite(nyi_long$xgf)), all(is.finite(nyi_long$xga)),
  all(nyi_long$xgf >= 0), all(nyi_long$xga >= 0),
  all(nyi_long$pos %in% c("F", "D"))
)

# Every shot should appear exactly five times (one row per skater), and its
# xgf / xga should be identical across those five rows.
shot_check <- nyi_long %>%
  group_by(game_id, event_id) %>%
  summarise(
    rows      = n(),
    skaters   = n_distinct(skater_id),
    gf_values = n_distinct(xgf),
    ga_values = n_distinct(xga),
    .groups = "drop"
  )

stopifnot(
  all(shot_check$rows == 5L),
  all(shot_check$skaters == 5L),
  all(shot_check$gf_values == 1L),
  all(shot_check$ga_values == 1L)
)

# Each skater ID should map to exactly one name/position.
player_lookup <- nyi_long %>% distinct(skater_id, player_name, pos)
stopifnot(!anyDuplicated(player_lookup$skater_id))


# B2. One summary function for game-level totals ------------------------------
# Input: one row per game with columns events, xgf, xga.
# Reused for pairs, trios, and the together/apart comparisons.
#
# Output includes:
#   - rates per 100 events (xGF, xGA, net) and xG share
#   - how concentrated the sample is (largest_game_share)
#   - how many games were net positive / net negative
#   - leave-one-game-out min/max for xGF, xGA, and net rates
#     (sensitivity ranges, not confidence intervals)

summarize_games <- function(data) {
  events <- sum(data$events)
  gf     <- sum(data$xgf)
  ga     <- sum(data$xga)

  # Leave-one-game-out: recompute each rate with one game removed at a time.
  remaining <- events - data$events
  loo <- matrix(NA_real_, nrow = 2L, ncol = 3L)
  if (nrow(data) > 1L) {
    rates <- 100 * cbind(
      gf - data$xgf,
      ga - data$xga,
      (gf - ga) - (data$xgf - data$xga)
    ) / remaining
    loo <- apply(rates, 2, range)
  }

  tibble::tibble(
    events = events,
    games  = nrow(data),

    xgf_per_100 = if (events > 0) 100 * gf / events else NA_real_,
    xga_per_100 = if (events > 0) 100 * ga / events else NA_real_,
    net_per_100 = if (events > 0) 100 * (gf - ga) / events else NA_real_,
    xg_share_pct = if (gf + ga > 0) 100 * gf / (gf + ga) else NA_real_,

    largest_game_share = if (events > 0) max(data$events) / events else NA_real_,
    positive_games     = sum(data$xgf > data$xga),
    negative_games     = sum(data$xgf < data$xga),

    loo_xgf_min = loo[1, 1], loo_xgf_max = loo[2, 1],
    loo_xga_min = loo[1, 2], loo_xga_max = loo[2, 2],
    loo_net_min = loo[1, 3], loo_net_max = loo[2, 3]
  )
}


# B3. Observed pairs (including the pairs used in partner comparisons) --------
# Self-join the long data on game, shot, and position so that each pair of
# same-position skaters on the ice for a shot appears once (player_a < player_b).

pair_events <- nyi_long %>%
  select(game_id, event_id, pos,
         player_a = skater_id, name_a = player_name, xgf, xga) %>%
  inner_join(
    nyi_long %>%
      select(game_id, event_id, pos,
             player_b = skater_id, name_b = player_name),
    by = c("game_id", "event_id", "pos"),
    relationship = "many-to-many"
  ) %>%
  filter(player_a < player_b)

# Pair totals by game ...
nyi_pair_by_game <- pair_events %>%
  group_by(pos, player_a, name_a, player_b, name_b, game_id) %>%
  summarise(events = n(), xgf = sum(xgf), xga = sum(xga), .groups = "drop")

# ... and the full pair report across all games.
nyi_pair_report <- nyi_pair_by_game %>%
  group_by(pos, player_a, name_a, player_b, name_b) %>%
  group_modify(~ summarize_games(.x)) %>%
  ungroup() %>%
  mutate(pair = paste(name_a, name_b, sep = " / ")) %>%
  arrange(pos, desc(events))


# B4. Observed forward trios ---------------------------------------------------
# Only shots with exactly three forwards (and therefore two defensemen) on the
# ice are included. Each shot is labeled with its sorted forward trio.

nyi_trio_shots <- nyi_long %>%
  filter(pos == "F") %>%
  group_by(game_id, event_id) %>%
  summarise(
    forwards = n(),
    trio_id  = paste(sort(skater_id), collapse = "_"),
    trio     = paste(player_name[order(skater_id)], collapse = " / "),
    xgf      = first(xgf),
    xga      = first(xga),
    .groups = "drop"
  ) %>%
  filter(forwards == 3L)

nyi_trio_by_game <- nyi_trio_shots %>%
  group_by(trio_id, trio, game_id) %>%
  summarise(events = n(), xgf = sum(xgf), xga = sum(xga), .groups = "drop")

nyi_trio_report <- nyi_trio_by_game %>%
  group_by(trio_id, trio) %>%
  group_modify(~ summarize_games(.x)) %>%
  ungroup() %>%
  arrange(desc(events))


# B5. Candidate tables by deployment objective --------------------------------
# The full reports above keep every unit. The floors (MIN_EVENTS, MIN_GAMES)
# only trim what shows up in these shortlists.

forward_candidates <- nyi_trio_report %>%
  filter(events >= MIN_EVENTS, games >= MIN_GAMES) %>%
  rename(unit = trio)

defense_candidates <- nyi_pair_report %>%
  filter(pos == "D", events >= MIN_EVENTS, games >= MIN_GAMES) %>%
  rename(unit = pair)

# Ranked option lists, one per objective:
#   Offense  -> highest xGF per 100 (forward trios)
#   Defense  -> lowest xGA per 100  (defense pairs)
#   Balanced -> highest net per 100 (forward trios and defense pairs)
offensive_forward_options <- forward_candidates %>% arrange(desc(xgf_per_100))
defensive_pair_options    <- defense_candidates %>% arrange(xga_per_100)
balanced_forward_options  <- forward_candidates %>% arrange(desc(net_per_100))
balanced_pair_options     <- defense_candidates %>% arrange(desc(net_per_100))

# Top three from each list, stacked into one shortlist.
candidate_shortlist <- bind_rows(
  head(offensive_forward_options, 3) %>% mutate(objective = "Offense",  unit_type = "Forward trio"),
  head(defensive_pair_options,    3) %>% mutate(objective = "Defense",  unit_type = "Defense pair"),
  head(balanced_forward_options,  3) %>% mutate(objective = "Balanced", unit_type = "Forward trio"),
  head(balanced_pair_options,     3) %>% mutate(objective = "Balanced", unit_type = "Defense pair")
) %>%
  select(
    objective, unit_type, unit, events, games,
    xgf_per_100, xga_per_100, net_per_100,
    loo_xgf_min, loo_xgf_max,
    loo_xga_min, loo_xga_max,
    loo_net_min, loo_net_max,
    largest_game_share
  )


# B6. Together vs. apart evidence for the partnerships already reviewed -------
# Edit these names when applying the script to another team.
#   Defense: Schaefer with Pulock, DeAngelo, or Pelech
#   Forward: Barzal with Lee, Horvat, or Duclair

target_pairs <- nyi_pair_report %>%
  filter(
    (name_a == "Matthew Schaefer" & name_b %in% c("Ryan Pulock", "Tony DeAngelo", "Adam Pelech")) |
    (name_b == "Matthew Schaefer" & name_a %in% c("Ryan Pulock", "Tony DeAngelo", "Adam Pelech")) |
    (name_a == "Mathew Barzal"    & name_b %in% c("Anders Lee", "Bo Horvat", "Anthony Duclair")) |
    (name_b == "Mathew Barzal"    & name_a %in% c("Anders Lee", "Bo Horvat", "Anthony Duclair"))
  )

# For one pair, compare three situations using only games they both played:
#   1. Together
#   2. Player A on the ice without player B
#   3. Player B on the ice without player A
compare_partnership <- function(pair_row) {
  together <- pair_events %>%
    filter(player_a == pair_row$player_a, player_b == pair_row$player_b)

  keys         <- together %>% distinct(game_id, event_id)
  shared_games <- unique(together$game_id)

  a_apart <- nyi_long %>%
    filter(skater_id == pair_row$player_a, game_id %in% shared_games) %>%
    anti_join(keys, by = c("game_id", "event_id"))

  b_apart <- nyi_long %>%
    filter(skater_id == pair_row$player_b, game_id %in% shared_games) %>%
    anti_join(keys, by = c("game_id", "event_id"))

  situations <- list(together, a_apart, b_apart)
  labels <- c(
    "Together",
    paste(pair_row$name_a, "without partner"),
    paste(pair_row$name_b, "without partner")
  )

  bind_rows(lapply(seq_along(situations), function(i) {
    game_totals <- situations[[i]] %>%
      group_by(game_id) %>%
      summarise(events = n(), xgf = sum(xgf), xga = sum(xga), .groups = "drop")

    summarize_games(game_totals) %>%
      mutate(pair = pair_row$pair, situation = labels[i], .before = 1)
  }))
}

nyi_together_apart <- bind_rows(lapply(seq_len(nrow(target_pairs)), function(i) {
  compare_partnership(target_pairs[i, ])
}))


# B7. Stability of the together/apart gap -------------------------------------
# For each shared game, drop it and recompute the gap between the pair's net
# rate together and each player's net rate apart. We then report how often the
# gap stays above zero for BOTH players, and how often it stays below zero for
# BOTH. Runs where either "apart" sample is empty are not counted as valid.

pair_gap_stability <- function(pair_row) {
  shared_games <- nyi_pair_by_game %>%
    filter(player_a == pair_row$player_a, player_b == pair_row$player_b) %>%
    pull(game_id)

  results <- lapply(shared_games, function(omitted_game) {
    kept_games <- setdiff(shared_games, omitted_game)

    together <- pair_events %>%
      filter(player_a == pair_row$player_a, player_b == pair_row$player_b,
             game_id %in% kept_games)

    keys <- together %>% distinct(game_id, event_id)

    apart <- nyi_long %>%
      filter(skater_id %in% c(pair_row$player_a, pair_row$player_b),
             game_id %in% kept_games) %>%
      anti_join(keys, by = c("game_id", "event_id"))

    # Net xG per 100 events for a set of shot rows.
    net_rate <- function(data) {
      if (nrow(data) == 0L) return(NA_real_)
      100 * sum(data$xgf - data$xga) / nrow(data)
    }

    together_rate <- net_rate(together)

    tibble::tibble(
      gap_a = together_rate - net_rate(apart[apart$skater_id == pair_row$player_a, ]),
      gap_b = together_rate - net_rate(apart[apart$skater_id == pair_row$player_b, ])
    )
  })

  gaps  <- bind_rows(results)
  valid <- is.finite(gaps$gap_a) & is.finite(gaps$gap_b)

  tibble::tibble(
    pair           = pair_row$pair,
    attempted_runs = length(shared_games),
    valid_runs     = sum(valid),
    above_both_pct = if (any(valid)) {
      100 * mean(gaps$gap_a[valid] > 0 & gaps$gap_b[valid] > 0)
    } else NA_real_,
    below_both_pct = if (any(valid)) {
      100 * mean(gaps$gap_a[valid] < 0 & gaps$gap_b[valid] < 0)
    } else NA_real_
  )
}

nyi_pair_stability <- bind_rows(lapply(seq_len(nrow(target_pairs)), function(i) {
  pair_gap_stability(target_pairs[i, ])
}))


# ==============================================================================
# Main outputs
# ==============================================================================
# Rankings are shortlist aids. Before choosing the final few options to discuss
# with coaches, consider availability, positions, sample size, and deployment.

print(candidate_shortlist, n = Inf, width = Inf)
View(candidate_shortlist)

# Uncomment any of these to inspect the full underlying tables:
# View(nyi_trio_report)      # All observed forward trios and stability ranges
# View(nyi_pair_report)      # All observed pairs and stability ranges
# View(nyi_together_apart)   # Same-game together/apart evidence
# View(nyi_pair_stability)   # Stability of the partner comparisons


# B5.5 Lineups by objective: best overall, offense-maximized, defense-maximized -
# Builds three full lineups (4 forward lines + 3 defense pairs) from the shortlist
# candidates (forward_candidates, defense_candidates), using non-overlapping
# units and larger weights for higher deployment slots.
#   Best overall lineup -> highest weighted net xG per 100 (forward trios and D pairs)
#   Offense lineup      -> highest weighted xGF per 100    (forward trios and D pairs)
#   Defense lineup      -> lowest weighted xGA per 100     (forward trios and D pairs)
# Output tables: best_overall_lineup_table, offense_lineup_table,
# defense_lineup_table, lineup_score_summary.

forward_weights <- c(0.35, 0.30, 0.20, 0.15)
defense_weights <- c(0.45, 0.35, 0.20)

forward_slots <- c("First Line", "Second Line", "Third Line", "Fourth Line")
defense_slots <- c("First Pair", "Second Pair", "Third Pair")

# Best weighted set of non-overlapping units (higher score = better; minimize
# objectives are handled by passing negated scores).
find_best_weighted_units <- function(units, scores, weights, max_combinations = 5e6) {
  
  n_units <- length(weights)
  
  if (length(units) < n_units) {
    stop("Not enough eligible units to fill all lineup positions.")
  }
  
  if (choose(length(units), n_units) > max_combinations) {
    stop("Too many combinations (", format(choose(length(units), n_units), big.mark = ","),
         "). Raise MIN_EVENTS / MIN_GAMES to shorten the candidate list.")
  }
  
  combinations <- combn(seq_along(units), n_units, simplify = FALSE)
  
  valid_combinations <- combinations[
    vapply(combinations, function(idx) !anyDuplicated(unlist(units[idx])), logical(1))
  ]
  
  if (length(valid_combinations) == 0L) {
    stop("No valid non-overlapping lineup combinations found.")
  }
  
  # The best-scoring unit gets the largest weight
  combination_scores <- vapply(valid_combinations, function(idx) {
    sum(weights * sort(scores[idx], decreasing = TRUE))
  }, numeric(1))
  
  best_units <- valid_combinations[[which.max(combination_scores)]]
  best_units <- best_units[order(scores[best_units], decreasing = TRUE)]
  
  list(selected = best_units, score = max(combination_scores))
}

# Full lineup for one objective, returned as one table plus the weighted scores
build_objective_lineup <- function(objective, rate_col, minimize = FALSE) {
  
  direction <- if (minimize) -1 else 1
  
  lineup_forwards <- forward_candidates %>% filter(is.finite(.data[[rate_col]]))
  lineup_defense  <- defense_candidates %>% filter(is.finite(.data[[rate_col]]))
  
  forward_ids <- strsplit(as.character(lineup_forwards$trio_id), "_")
  defense_ids <- lapply(seq_len(nrow(lineup_defense)), function(i) {
    c(as.character(lineup_defense$player_a[i]), as.character(lineup_defense$player_b[i]))
  })
  
  best_f <- find_best_weighted_units(forward_ids, direction * lineup_forwards[[rate_col]], forward_weights)
  best_d <- find_best_weighted_units(defense_ids, direction * lineup_defense[[rate_col]], defense_weights)
  
  pick_units <- function(data, selected, unit_type, slots, weights) {
    data %>%
      slice(selected) %>%
      mutate(
        objective         = objective,
        unit_type         = unit_type,
        deployment_slot   = slots,
        deployment_weight = weights,
        weighted_value    = .data[[rate_col]] * deployment_weight
      ) %>%
      select(objective, unit_type, deployment_slot, deployment_weight, unit,
             events, games, xgf_per_100, xga_per_100, net_per_100, weighted_value)
  }
  
  table <- bind_rows(
    pick_units(lineup_forwards, best_f$selected, "Forward line", forward_slots, forward_weights),
    pick_units(lineup_defense,  best_d$selected, "Defense pair", defense_slots, defense_weights)
  ) %>%
    mutate(across(c(xgf_per_100, xga_per_100, net_per_100, weighted_value), ~ round(.x, 2)))
  
  list(
    table         = table,
    forward_score = round(direction * best_f$score, 2),   # original scale
    defense_score = round(direction * best_d$score, 2)
  )
}

overall_lineup <- build_objective_lineup("Best overall", "net_per_100", minimize = FALSE)
offense_lineup <- build_objective_lineup("Offense",      "xgf_per_100", minimize = FALSE)
defense_lineup <- build_objective_lineup("Defense",      "xga_per_100", minimize = TRUE)

best_overall_lineup_table <- overall_lineup$table
offense_lineup_table      <- offense_lineup$table
defense_lineup_table      <- defense_lineup$table

lineup_score_summary <- tibble::tibble(
  objective     = c("Best overall", "Offense", "Defense"),
  metric        = c("Weighted net xG per 100 (higher is better)",
                    "Weighted xGF per 100 (higher is better)",
                    "Weighted xGA per 100 (lower is better)"),
  forward_lines = c(overall_lineup$forward_score, offense_lineup$forward_score, defense_lineup$forward_score),
  defense_pairs = c(overall_lineup$defense_score, offense_lineup$defense_score, defense_lineup$defense_score)
)

View(best_overall_lineup_table)
View(offense_lineup_table)
View(defense_lineup_table)
View(lineup_score_summary)

# B5.6 Presentable lineup report -----------------------------------------------
# Turns the lineup tables from B5.5 into formatted tables (forward lines and
# defense pairs for each objective, plus the score summary) on one scrollable
# page. Prints in the RStudio Viewer; also saved as lineup_report.html.

library(knitr)
library(kableExtra)
library(htmltools)

lineup_css <- "
  .lineup-wrap { font-family: -apple-system, 'Segoe UI', Helvetica, Arial, sans-serif; color: #333;
                 max-width: 760px; margin: 18px auto; font-size: 13px; }
  .lineup-wrap h3 { font-size: 22px; margin: 28px 0 6px; font-weight: 700; }
  .lineup-wrap p.note { margin: 0 0 14px; color: #444; }
  .lineup-wrap table { border-collapse: collapse; margin: 0 auto 18px; }
  .lineup-wrap caption { caption-side: top; text-align: center; font-size: 15px; padding: 7px 0;
                         border-top: 1px solid #999; color: #333; }
  .lineup-wrap th { text-align: left; padding: 6px 8px; border-bottom: 2px solid #ddd; font-weight: 700; }
  .lineup-wrap td { padding: 7px 8px; border-top: 1px solid #ddd; vertical-align: top; }
  .lineup-wrap tbody tr:nth-child(odd) { background: #f2f2f2; }
  .lineup-wrap td:first-child { white-space: nowrap; }
  .lineup-wrap table { border-bottom: 1px solid #999; }
"

# One formatted table (forward lines or defense pairs) for one lineup
lineup_kable <- function(data, caption, width) {
  data %>%
    transmute(
      Slot = deployment_slot, Unit = unit,
      `Shot events` = as.integer(events), Games = as.integer(games),
      `xGF/100` = sprintf("%.2f", xgf_per_100),
      `xGA/100` = sprintf("%.2f", xga_per_100),
      `Net/100` = sprintf("%.2f", net_per_100)
    ) %>%
    kbl(format = "html", caption = caption, align = "llrrrrr", escape = TRUE,
        table.attr = sprintf('style="width:%s;"', width)) %>%
    as.character() %>%
    HTML()
}

# One lineup section: heading, one-line description, forward table, defense table
lineup_section <- function(lineup_table, heading, description) {
  label <- tools::toTitleCase(lineup_table$objective[1])
  tagList(
    h3(heading),
    p(class = "note", description),
    lineup_kable(filter(lineup_table, unit_type == "Forward line"), paste0(label, ": Forward Lines"), "100%"),
    lineup_kable(filter(lineup_table, unit_type == "Defense pair"), paste0(label, ": Defense Pairs"), "90%")
  )
}

# Score summary table
summary_section <- function(score_summary) {
  tbl <- score_summary %>%
    transmute(Lineup = objective, Metric = metric,
              `Forward lines` = sprintf("%.2f", forward_lines),
              `Defense pairs` = sprintf("%.2f", defense_pairs)) %>%
    kbl(format = "html", align = "llrr",
        table.attr = 'style="width:100%;"') %>%
    as.character() %>%
    HTML()
  tagList(h3("Weighted Lineup Scores"),
          p(class = "note", "Weighted by deployment slot. Defense is weighted xGA, so lower is better."),
          tbl)
}

lineup_report <- browsable(
  tagList(
    tags$style(HTML(lineup_css)),
    div(class = "lineup-wrap",
        lineup_section(best_overall_lineup_table, "Best Overall Lineup",
                       "Maximizes net xG per 100 shot events."),
        lineup_section(offense_lineup_table, "Offense-Maximized Lineup",
                       "Maximizes xGF per 100 shot events."),
        lineup_section(defense_lineup_table, "Defense-Maximized Lineup",
                       "Minimizes xGA per 100 shot events (lower is better)."),
        summary_section(lineup_score_summary))
  )
)

save_html(lineup_report, "lineup_report.html")   # standalone file you can share
lineup_report                                     # shows the report in the Viewer
