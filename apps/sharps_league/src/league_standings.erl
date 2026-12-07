-module(league_standings).

-export([portfolio/3, standings/2, change/3, recorded/2]).

-define(PUT_IN_BY_HAND, [commissioner_adjustment, season_settlement]).

-type utc() :: {utc, integer()}.

-type standing() :: #{owner := binary(), rank := pos_integer(), alpha_units := integer(),
                      portfolio_value_units := integer(),
                      change_units := integer() | no_earlier_poll}.

-spec portfolio(binary(), utc(), league_state:state()) -> football_portfolio:portfolio().
portfolio(Owner, Now, State) ->
    football_portfolio:value(
      #{stage => league_state:buyback_stage(Now, State),
        holdings => [#{rank => league_state:rank(Team, State),
                       market_value_units => league_state:market_value(Team, State)}
                     || Team <- league_state:held_by(Owner, State)],
        cash_units => league_state:funds(Owner, State),
        contributed_units => proplists:get_value(Owner, league_state:contributions(State)),
        adjustments_units => lists:sum([Amount
                                        || #{owner := Holder, type := Type,
                                             amount_units := Amount}
                                               <- league_state:owner_ledger(State),
                                           Holder =:= Owner,
                                           lists:member(Type, ?PUT_IN_BY_HAND)])}).

-spec standings(utc(), league_state:state()) -> [standing()].
standings(Now, #{owner_order := Owners} = State) ->
    [Standing#{change_units => change(Owner, Now, State)}
     || #{owner := Owner} = Standing
            <- football_portfolio:standings(
                 [maps:merge(#{owner => Owner},
                             maps:with([alpha_units, portfolio_value_units],
                                       portfolio(Owner, Now, State)))
                  || Owner <- Owners])].

-spec change(binary(), utc(), league_state:state()) -> integer() | no_earlier_poll.
change(Owner, Now, State) ->
    case league_state:earlier_portfolio(Owner, State) of
        no_earlier_poll -> no_earlier_poll;
        Earlier -> maps:get(portfolio_value_units, portfolio(Owner, Now, State)) - Earlier
    end.

-spec recorded(utc(), league_state:state()) -> [league_state:event()].
recorded(_Now, #{poll_weeks := []}) ->
    [];
recorded(Now, #{poll_weeks := Weeks, owner_order := Owners} = State) ->
    [{portfolios_recorded,
      #{week => lists:last(Weeks),
        values => #{Owner => maps:get(portfolio_value_units, portfolio(Owner, Now, State))
                    || Owner <- Owners}}}].
