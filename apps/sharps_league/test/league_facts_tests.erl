-module(league_facts_tests).

-include_lib("eunit/include/eunit.hrl").

-define(KICKOFF, 2000000).

-define(KEY, (key(1))).

-define(OPENING_LINE, {home_spread_tenths, -35}).

-define(MOVED_LINE, {home_spread_tenths, -70}).

-define(POINTS, #{home_points => 21, away_points => 14}).

line_quotes_test_() ->
    [{"a line quoted before the freeze is recorded",
      ?_assertEqual([quote(?MOVED_LINE, ?KICKOFF - 1801)],
                    recorded(quote(?MOVED_LINE, ?KICKOFF - 1801)))},
     {"§11: a line quoted as it freezes is not; catches =< for <",
      ?_assertEqual([], recorded(quote(?MOVED_LINE, ?KICKOFF - 1800)))},
     {"the line it already has is not recorded again",
      ?_assertEqual([], recorded(quote(?OPENING_LINE, ?KICKOFF - 7200)))},
     {"a line for a game not on the schedule is not recorded",
      ?_assertEqual([], recorded({line_quoted, key(2), ?MOVED_LINE,
                                  {utc, ?KICKOFF - 7200}}))},
     {"a recorded quote moves the line",
      ?_assertMatch(#{line := ?MOVED_LINE},
                    league_state:game(?KEY, applied([quote(?MOVED_LINE, ?KICKOFF - 7200)])))}].

finals_test_() ->
    Final = {game_final, ?KEY, ?POINTS, {utc, ?KICKOFF + 12000}},
    Played = applied([Final]),
    [{"a game's first final score is recorded",
      ?_assertEqual([Final], recorded(Final))},
     {"a second is not",
      ?_assertEqual([], league_facts:recorded(
                          {game_final, ?KEY, #{home_points => 28, away_points => 14},
                           {utc, ?KICKOFF + 13000}}, Played))},
     {"a final score for a game not on the schedule is not recorded",
      ?_assertEqual([], recorded({game_final, key(2), ?POINTS,
                                  {utc, ?KICKOFF + 12000}}))},
     {"a game still to play has not finished",
      ?_assertEqual(battles_being_created,
                    league_state:battle_season({utc, ?KICKOFF + 99999}, scheduled()))},
     {"a game is final from the moment its score is reported",
      ?_assertEqual({battles_being_created, battles_over},
                    {league_state:battle_season({utc, ?KICKOFF + 11999}, Played),
                     league_state:battle_season({utc, ?KICKOFF + 12000}, Played)})}].

resync_test_() ->
    Moved = applied([quote(?MOVED_LINE, ?KICKOFF - 7200),
                     {game_final, ?KEY, ?POINTS, {utc, ?KICKOFF + 12000}}]),
    Resynced = league_state:apply_event({schedule_synced, [still_to_play(?KICKOFF + 600)]},
                                        Moved),
    [{"a resync keeps the line quoted since",
      ?_assertMatch(#{line := ?MOVED_LINE}, league_state:game(?KEY, Resynced))},
     {"a resync keeps the final score",
      ?_assertMatch(#{final_at := {utc, _}, home_points := 21},
                    league_state:game(?KEY, Resynced))},
     {"a resync moves the kickoff",
      ?_assertMatch(#{kickoff := {utc, ?KICKOFF + 600}}, league_state:game(?KEY, Resynced))}].

quote(Line, At) ->
    {line_quoted, ?KEY, Line, {utc, At}}.

recorded(Fact) ->
    league_facts:recorded(Fact, scheduled()).

applied(Facts) ->
    lists:foldl(fun(Fact, Before) ->
                        lists:foldl(fun league_state:apply_event/2, Before,
                                    league_facts:recorded(Fact, Before))
                end, scheduled(), Facts).

scheduled() ->
    league_state:apply_event({schedule_synced, [still_to_play(?KICKOFF)]},
                             league_state:new(opening())).

still_to_play(Kickoff) ->
    maps:merge(?KEY, #{kickoff => {utc, Kickoff}, line => ?OPENING_LINE}).

key(Week) ->
    #{season_type => regular, week => Week, home_team => <<"Utah">>,
      away_team => <<"Iowa">>}.

opening() ->
    {league_opened, #{settings => #{max_teams => 2, stake_units => 700},
                      commissioner => <<"Cy">>, owners => [<<"Cy">>, <<"Bo">>],
                      teams => [<<"Utah">>, <<"Iowa">>]}}.
