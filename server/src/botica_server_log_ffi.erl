-module(botica_server_log_ffi).
-export([hide_state/0, filter/2]).

%% Cuando un proceso se cae, Erlang escribe su estado completo en el registro, y el de la conexión
%% a PostgreSQL lleva la contraseña. Aquí esos informes se cambian por una línea con el motivo.
hide_state() ->
    _ = logger:remove_primary_filter(botica_hide_state),
    ok = logger:add_primary_filter(botica_hide_state, {fun ?MODULE:filter/2, []}),
    nil.

filter(#{msg := {report, #{label := {supervisor, progress}}}}, _) ->
    stop;
filter(#{msg := {report, #{label := {What, Event}} = Report}} = Log, _) when
    What =:= gen_statem; What =:= gen_server; What =:= proc_lib; What =:= supervisor
->
    Text = io_lib:format("Un proceso terminó (~p ~p): ~p", [What, Event, reason(Report)]),
    Log#{msg := {string, unicode:characters_to_binary(Text)}, meta := maps:with([time, gl, pid], maps:get(meta, Log))};
filter(Log, _) ->
    Log.

%% Solo el nombre del error, sin argumentos ni pila.
reason(#{reason := Reason}) -> name(Reason);
reason(#{report := Fields}) when is_list(Fields) ->
    case lists:flatten([Fields]) of
        Flat ->
            case lists:keyfind(reason, 1, Flat) of
                {_, Reason} -> name(Reason);
                false ->
                    case lists:keyfind(error_info, 1, Flat) of
                        {_, Info} -> name(Info);
                        false -> sin_detalle
                    end
            end
    end;
reason(_) -> sin_detalle.

name(Reason) when is_atom(Reason) -> Reason;
name({Class, Reason, _}) when is_atom(Class) -> {Class, name(Reason)};
name({Reason, _}) when is_atom(Reason) -> Reason;
name(_) -> sin_detalle.
