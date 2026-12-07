-module(league).

-behaviour(gen_server).

-export([open/2, open/3, act/2, observe/2, catch_up/2, record_portfolios/2, state/1,
         close/1]).

-export([init/1, handle_call/3, handle_cast/2, handle_info/2]).

-export_type([clock/0]).

-define(LONGEST_SLEEP_SECONDS, 3600).

-type utc() :: {utc, integer()}.

-type clock() :: held_by_caller | wall.

-type league() :: #{log := league_log:log(), state := league_state:state(),
                    clock := clock(), alarm := reference() | no_alarm}.

-type call() :: {act, league_commands:request()}
              | {observe, league_state:event()}
              | {catch_up, utc()}
              | {record_portfolios, utc()}
              | state.

-spec open(file:filename(), league_state:event()) -> {ok, pid()}.
open(Directory, Opening) ->
    open(Directory, Opening, held_by_caller).

-spec open(file:filename(), league_state:event(), clock()) -> {ok, pid()}.
open(Directory, Opening, Clock) ->
    {ok, League} = gen_server:start_link(?MODULE, {Directory, Opening, Clock}, []),
    {ok, League}.

-spec act(pid(), league_commands:request()) -> ok | {refused, term()}.
act(League, Request) ->
    gen_server:call(League, {act, Request}).

-spec observe(pid(), league_state:event()) -> ok.
observe(League, Fact) ->
    gen_server:call(League, {observe, Fact}).

-spec catch_up(pid(), utc()) -> ok.
catch_up(League, Now) ->
    gen_server:call(League, {catch_up, Now}).

-spec record_portfolios(pid(), utc()) -> ok.
record_portfolios(League, Now) ->
    gen_server:call(League, {record_portfolios, Now}).

-spec state(pid()) -> league_state:state().
state(League) ->
    gen_server:call(League, state).

-spec close(pid()) -> ok.
close(League) ->
    gen_server:stop(League).

-spec init({file:filename(), league_state:event(), clock()}) -> {ok, league()}.
init({Directory, {league_opened, #{}} = Opening, Clock}) ->
    {ok, Log} = league_log:open(Directory, self()),
    History = case league_log:events(Log) of
                  [] -> ok = league_log:append(Log, [Opening]), [Opening];
                  Recorded -> Recorded
              end,
    [Opened | Since] = History,
    Replayed = lists:foldl(fun league_state:apply_event/2, league_state:new(Opened), Since),
    {ok, kept_up(#{log => Log, state => Replayed, clock => Clock, alarm => no_alarm})}.

-spec handle_call(call(), gen_server:from(), league()) -> {reply, term(), league()}.
handle_call({act, Request}, _From, #{state := State} = League) ->
    case league_commands:decide(Request, State) of
        {ok, Events} -> {reply, ok, kept_up(record(Events, League))};
        Refused -> {reply, Refused, League}
    end;
handle_call({catch_up, Now}, _From, #{state := State} = League) ->
    {reply, ok, record(league_catch_up:catch_up(Now, State), League)};
handle_call({observe, Fact}, _From, #{state := State} = League) ->
    {reply, ok, kept_up(record(league_facts:recorded(Fact, State), League))};
handle_call({record_portfolios, Now}, _From, #{state := State} = League) ->
    {reply, ok, record(league_standings:recorded(Now, State), League)};
handle_call(state, _From, #{state := State} = League) ->
    {reply, State, League}.

-spec handle_cast(term(), league()) -> {noreply, league()}.
handle_cast(_Ignored, League) ->
    {noreply, League}.

-spec handle_info({due, reference()} | term(), league()) -> {noreply, league()}.
handle_info({due, Alarm}, #{alarm := Alarm} = League) ->
    {noreply, kept_up(League#{alarm := no_alarm})};
handle_info(_Stale, League) ->
    {noreply, League}.

kept_up(#{clock := held_by_caller} = League) ->
    League;
kept_up(#{clock := wall, state := State} = League) ->
    Now = {utc, erlang:system_time(second)},
    CaughtUp = record(league_catch_up:catch_up(Now, State), League),
    alarm_set(league_catch_up:next_due(Now, maps:get(state, CaughtUp)), Now, CaughtUp).

alarm_set(Due, {utc, Now}, League) ->
    Seconds = case Due of
                  nothing_scheduled -> ?LONGEST_SLEEP_SECONDS;
                  {utc, At} -> min(At - Now, ?LONGEST_SLEEP_SECONDS)
              end,
    Alarm = make_ref(),
    _Timer = erlang:send_after(Seconds * 1000, self(), {due, Alarm}),
    League#{alarm := Alarm}.

record([], League) ->
    League;
record(Events, #{log := Log, state := State} = League) ->
    ok = league_log:append(Log, Events),
    League#{state := lists:foldl(fun league_state:apply_event/2, State, Events)}.
