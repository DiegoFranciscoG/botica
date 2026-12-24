-module(http_test_ffi).
-export([open/2, send/2, read_until/2, close/1]).

%% Un cliente mínimo para hablar con el servidor como lo haría un navegador, también en vivo.
open(Port, Request) ->
    {ok, Socket} = gen_tcp:connect({127, 0, 0, 1}, Port, [binary, {active, false}], 2000),
    ok = gen_tcp:send(Socket, Request),
    Socket.

send(Port, Request) ->
    Socket = open(Port, Request),
    Answer = read_all(Socket, <<>>),
    gen_tcp:close(Socket),
    Answer.

%% Lee la cabecera y después tantos bytes como diga content-length.
read_all(Socket, Seen) ->
    case binary:split(Seen, <<"\r\n\r\n">>) of
        [Head, Body] ->
            {match, [Length]} = re:run(
                Head, "content-length: (\\d+)", [caseless, {capture, all_but_first, list}]
            ),
            case byte_size(Body) >= list_to_integer(Length) of
                true -> Seen;
                false -> read_more(Socket, Seen)
            end;
        _ ->
            read_more(Socket, Seen)
    end.

read_more(Socket, Seen) ->
    {ok, More} = gen_tcp:recv(Socket, 0, 3000),
    read_all(Socket, <<Seen/binary, More/binary>>).

read_until(Socket, Wanted) -> read_until(Socket, Wanted, <<>>).

read_until(Socket, Wanted, Seen) ->
    case binary:match(Seen, Wanted) of
        nomatch ->
            {ok, More} = gen_tcp:recv(Socket, 0, 3000),
            read_until(Socket, Wanted, <<Seen/binary, More/binary>>);
        _ -> Seen
    end.

close(Socket) -> gen_tcp:close(Socket), nil.
