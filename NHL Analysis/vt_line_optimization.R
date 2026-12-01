# ==============================================================================
# PART B: Build the recommendation tables
# ==============================================================================

DATA_FILE <- "vt_long.csv"

MIN_EVENTS <- 2L
MIN_GAMES  <- 1L

# B1. Load the prepared data and run sanity checks ----------------------------

vt_long <- read.csv(DATA_FILE)

required <- c("game_id", "event_id", "skater_id", "player_name", "pos", "xgf", "xga")
stopifnot(all(required %in% names(vt_long)), nrow(vt_long) > 0L)

# No missing values, no negative or infinite xG, and only F/D positions.
stopifnot(
  !anyNA(vt_long[required]),
  all(is.finite(vt_long$xgf)), all(is.finite(vt_long$xga)),
  all(vt_long$xgf >= 0), all(vt_long$xga >= 0),
  all(vt_long$pos %in% c("F", "D"))
)

# Every shot should appear exactly five times (one row per skater), and its
# xgf / xga should be identical across those five rows.
shot_check <- vt_long %>%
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
player_lookup <- vt_long %>% distinct(skater_id, player_name, pos)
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

pair_events <- vt_long %>%
  select(game_id, event_id, pos,
         player_a = skater_id, name_a = player_name, xgf, xga) %>%
  inner_join(
    vt_long %>%
      select(game_id, event_id, pos,
             player_b = skater_id, name_b = player_name),
    by = c("game_id", "event_id", "pos"),
    relationship = "many-to-many"
  ) %>%
  filter(player_a < player_b)

# Pair totals by game ...
vt_pair_by_game <- pair_events %>%
  group_by(pos, player_a, name_a, player_b, name_b, game_id) %>%
  summarise(events = n(), xgf = sum(xgf), xga = sum(xga), .groups = "drop")

# ... and the full pair report across all games.
vt_pair_report <- vt_pair_by_game %>%
  group_by(pos, player_a, name_a, player_b, name_b) %>%
  group_modify(~ summarize_games(.x)) %>%
  ungroup() %>%
  mutate(pair = paste(name_a, name_b, sep = " / ")) %>%
  arrange(pos, desc(events))


# B4. Observed forward trios ---------------------------------------------------
# Only shots with exactly three forwards (and therefore two defensemen) on the
# ice are included. Each shot is labeled with its sorted forward trio.

vt_trio_shots <- vt_long %>%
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

vt_trio_by_game <- vt_trio_shots %>%
  group_by(trio_id, trio, game_id) %>%
  summarise(events = n(), xgf = sum(xgf), xga = sum(xga), .groups = "drop")

vt_trio_report <- vt_trio_by_game %>%
  group_by(trio_id, trio) %>%
  group_modify(~ summarize_games(.x)) %>%
  ungroup() %>%
  arrange(desc(events))


# B5. Candidate tables by deployment objective --------------------------------
# The full reports above keep every unit. The floors (MIN_EVENTS, MIN_GAMES)
# only trim what shows up in these shortlists.

forward_candidates <- vt_trio_report %>%
  filter(events >= MIN_EVENTS, games >= MIN_GAMES) %>%
  rename(unit = trio)

defense_candidates <- vt_pair_report %>%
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

target_pairs <- vt_pair_report %>%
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
  
  a_apart <- vt_long %>%
    filter(skater_id == pair_row$player_a, game_id %in% shared_games) %>%
    anti_join(keys, by = c("game_id", "event_id"))
  
  b_apart <- vt_long %>%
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

vt_together_apart <- bind_rows(lapply(seq_len(nrow(target_pairs)), function(i) {
  compare_partnership(target_pairs[i, ])
}))


# B7. Stability of the together/apart gap -------------------------------------
# For each shared game, drop it and recompute the gap between the pair's net
# rate together and each player's net rate apart. We then report how often the
# gap stays above zero for BOTH players, and how often it stays below zero for
# BOTH. Runs where either "apart" sample is empty are not counted as valid.

pair_gap_stability <- function(pair_row) {
  shared_games <- vt_pair_by_game %>%
    filter(player_a == pair_row$player_a, player_b == pair_row$player_b) %>%
    pull(game_id)
  
  results <- lapply(shared_games, function(omitted_game) {
    kept_games <- setdiff(shared_games, omitted_game)
    
    together <- pair_events %>%
      filter(player_a == pair_row$player_a, player_b == pair_row$player_b,
             game_id %in% kept_games)
    
    keys <- together %>% distinct(game_id, event_id)
    
    apart <- vt_long %>%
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

vt_pair_stability <- bind_rows(lapply(seq_len(nrow(target_pairs)), function(i) {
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
# View(vt_trio_report)      # All observed forward trios and stability ranges
# View(vt_pair_report)      # All observed pairs and stability ranges
# View(vt_together_apart)   # Same-game together/apart evidence
# View(vt_pair_stability)   # Stability of the partner comparisons


# B5.5 Best overall lineup: weighted forward lines and defense pairs ---------
# Select four non-overlapping forward trios and three non-overlapping defense
# pairs. Higher deployment slots receive larger weights.

# Fixed deployment weights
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
