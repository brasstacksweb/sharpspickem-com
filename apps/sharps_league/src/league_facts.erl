-module(league_facts).

-export([recorded/2]).

-spec recorded(league_state:event(), league_state:state()) -> [league_state:event()].
recorded({line_quoted, Key, Line, QuotedAt} = Quote, State) ->
    case league_state:game(Key, State) of
        not_scheduled -> [];
        #{line := Line} -> [];
        #{kickoff := Kickoff} -> before_the_freeze(Quote, Kickoff, QuotedAt)
    end;
recorded({game_final, Key, _Points, _FinalAt} = Final, State) ->
    case league_state:game(Key, State) of
        not_scheduled -> [];
        #{final_at := _AlreadyFinal} -> [];
        #{} -> [Final]
    end;
recorded(Fact, _State) ->
    [Fact].

before_the_freeze(Quote, Kickoff, QuotedAt) ->
    case QuotedAt < football_battle:line_freezes_at(Kickoff) of
        true -> [Quote];
        false -> []
    end.
