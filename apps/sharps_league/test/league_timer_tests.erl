-module(league_timer_tests).

-include_lib("eunit/include/eunit.hrl").

-define(START, 1724342400).

a_league_on_the_wall_clock_settles_an_opening_when_its_moment_arrives_test() ->
    {ok, League} = league:open(directory(), opening(), wall),
    Soon = erlang:system_time(second) + 2,
    ok = league:observe(League, {openings_scheduled, [unpriced(Soon)]}),
    Waiting = league_state:openings(league:state(League)),
    Settled = settled_within(League, 4000),
    ok = league:close(League),
    ?assertEqual({[unpriced(Soon)], []}, {Waiting, Settled}).

a_league_on_the_wall_clock_catches_up_as_soon_as_a_fact_arrives_test() ->
    {ok, League} = league:open(directory(), opening(), wall),
    ok = league:observe(League, {openings_scheduled, [unpriced(?START)]}),
    Openings = league_state:openings(league:state(League)),
    ok = league:close(League),
    ?assertEqual([], Openings).

a_league_on_the_callers_clock_waits_to_be_caught_up_test() ->
    {ok, League} = league:open(directory(), opening()),
    ok = league:observe(League, {openings_scheduled, [unpriced(?START - 60)]}),
    Openings = league_state:openings(league:state(League)),
    ok = league:close(League),
    ?assertEqual([unpriced(?START - 60)], Openings).

next_due_test_() ->
    Kickoff = ?START + 7200,
    Game = #{week => 1, season_type => regular, home_team => <<"Utah">>,
             away_team => <<"Iowa">>, kickoff => {utc, Kickoff}, line => {home, 35},
             final_at => {utc, Kickoff + 12600}, home_points => 21, away_points => 14},
    Scheduled = lists:foldl(fun league_state:apply_event/2, league_state:new(opening()),
                            [{schedule_synced, [Game]},
                             {openings_scheduled, [unpriced(?START + 86400)]}]),
    [{"nothing is due in a league with no games and no openings",
      ?_assertEqual(nothing_scheduled,
                    league_catch_up:next_due({utc, ?START}, league_state:new(opening())))},
     {"the line freezes thirty minutes before kickoff",
      ?_assertEqual({utc, Kickoff - 1800}, league_catch_up:next_due({utc, ?START}, Scheduled))},
     {"kickoff stops a Battle being made",
      ?_assertEqual({utc, Kickoff},
                    league_catch_up:next_due({utc, Kickoff - 1800}, Scheduled))},
     {"the final score settles",
      ?_assertEqual({utc, Kickoff + 12600},
                    league_catch_up:next_due({utc, Kickoff}, Scheduled))},
     {"an opening is due at its moment",
      ?_assertEqual({utc, ?START + 86400},
                    league_catch_up:next_due({utc, Kickoff + 12600}, Scheduled))},
     {"a moment already reached is not due again",
      ?_assertEqual(nothing_scheduled,
                    league_catch_up:next_due({utc, ?START + 86400}, Scheduled))}].

settled_within(League, Milliseconds) when Milliseconds =< 0 ->
    league_state:openings(league:state(League));
settled_within(League, Milliseconds) ->
    case league_state:openings(league:state(League)) of
        [] -> [];
        _Waiting -> receive after 50 -> settled_within(League, Milliseconds - 50) end
    end.

unpriced(At) ->
    #{at => {utc, At}, priced => false}.

opening() ->
    {league_opened, #{settings => #{max_teams => 2, stake_units => 700},
                      commissioner => <<"Cy">>,
                      owners => [<<"Cy">>, <<"Bo">>, <<"Ann">>],
                      teams => [<<"Utah">>, <<"Iowa">>]}}.

directory() ->
    Directory = filename:join([os:getenv("TMPDIR", "/tmp"), "league_timer_tests",
                               integer_to_list(erlang:unique_integer([positive]))]),
    _ = file:del_dir_r(Directory),
    Directory.
