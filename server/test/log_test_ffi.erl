-module(log_test_ffi).
-export([crash_report/1, reasons/0, plain_line/1]).

crash_report(Password) ->
    Log = #{
        level => error,
        meta => #{time => 0},
        msg =>
            {report, #{
                label => {gen_statem, terminate},
                reason => {error, undef, [{crypto, hash, [Password], []}]},
                state => {disconnected, #{password => Password}}
            }}
    },
    show(botica_server_log_ffi:filter(Log, [])).

%% Las otras formas en que Erlang cuenta que algo terminó.
reasons() ->
    Report = fun(Label, Fields) ->
        show(botica_server_log_ffi:filter(#{level => error, meta => #{}, msg => {report, Fields#{label => Label}}}, []))
    end,
    [
        Report({supervisor, child_terminated}, #{report => [{reason, {shutdown, secreto}}]}),
        Report({proc_lib, crash}, #{report => [[{error_info, {exit, {badmatch, secreto}, []}}], []]}),
        Report({supervisor, start_error}, #{report => [{offender, secreto}]}),
        Report({gen_server, terminate}, #{reason => "secreto"}),
        Report({gen_server, no_handle_info}, #{})
    ].

plain_line(Text) ->
    show(botica_server_log_ffi:filter(#{level => info, meta => #{}, msg => {string, Text}}, [])).

show(stop) -> <<"nada">>;
show(#{msg := {string, Text}}) -> unicode:characters_to_binary(Text);
show(Other) -> unicode:characters_to_binary(io_lib:format("~tp", [Other])).
