-module(league_catch_up).

-export([catch_up/2, next_due/2]).

-type utc() :: {utc, integer()}.

-spec catch_up(utc(), league_state:state()) -> [league_state:event()].
catch_up(Now, State) ->
    {Events, _CaughtUp} =
        lists:foldl(fun(Step, {SoFar, Before}) ->
                            New = step(Step, Now, Before),
                            {SoFar ++ New, fold(New, Before)}
                    end, {[], State},
                    [openings, bind, settle, create, freeze, expire, pay]),
    Events.

-spec next_due(utc(), league_state:state()) -> utc() | nothing_scheduled.
next_due(After, State) ->
    case [Moment || Moment <- moments(State), Moment > After] of
        [] -> nothing_scheduled;
        Later -> lists:min(Later)
    end.

moments(State) ->
    [At || #{at := At} <- league_state:openings(State)]
        ++ lists:append([game_moments(Game) || Game <- league_state:games(State)]).

game_moments(#{kickoff := Kickoff, final_at := FinalAt}) ->
    [football_battle:line_freezes_at(Kickoff), Kickoff, FinalAt];
game_moments(#{kickoff := Kickoff}) ->
    [football_battle:line_freezes_at(Kickoff), Kickoff].

step(openings, Now, State) -> openings(Now, State);
step(bind, Now, State) -> league_battles:bound(Now, State);
step(settle, Now, State) -> league_battles:settled(Now, State);
step(create, Now, State) -> battles_created(Now, State);
step(freeze, Now, State) -> league_playoff:frozen(Now, State);
step(expire, Now, State) -> expired(Now, State);
step(pay, Now, State) -> league_playoff:paid(Now, State).

openings(Now, State) ->
    Due = [Opening || #{at := At} = Opening <- lists:sort(league_state:openings(State)),
                      At =< Now],
    lists:foldl(fun(Opening, Events) ->
                        Events ++ settled(Opening, Now, fold(Events, State))
                end, [], Due).

settled(#{priced := true} = Opening, Now, State) ->
    league_opening:settle(Opening, Now, State#{last_priced_opening := Now});
settled(Opening, Now, State) ->
    league_opening:settle(Opening, Now, State).

expired(Now, State) ->
    case league_state:season_over(Now, State) of
        true ->
            [{order_expired, Number}
             || #{number := Number} <- league_state:pending_orders(State)]
                ++ [{trade_expired, Number}
                    || #{number := Number} <- league_state:pending_trades(State)];
        false -> []
    end.

battles_created(Now, #{draft := #{stage := complete}} = State) ->
    league_battles:created(Now, State);
battles_created(_Now, _BeforeTheSeason) ->
    [].

fold(Events, State) ->
    lists:foldl(fun league_state:apply_event/2, State, Events).
