#!/usr/bin/env escript
%% Cobertura de los paquetes de Gleam que corren en Erlang.
%%   escript scripts/cobertura.escript 80 core server
%%
%% Gleam no trae medidor de cobertura, pero compila a módulos de Erlang con su código a la vista:
%% la herramienta `cover` de OTP los instrumenta y corre las mismas pruebas de EUnit. Las líneas que
%% cuenta son las del Erlang generado.

main([Minimum | Packages]) ->
    Results = [measure(Package) || Package <- Packages],
    {Covered, Missed} = lists:foldl(
        fun({C, M}, {Cs, Ms}) -> {C + Cs, M + Ms} end, {0, 0}, Results
    ),
    Total = percent(Covered, Missed),
    io:format("~nTotal ~.1f%~n", [Total]),
    case Total >= list_to_integer(Minimum) of
        true -> ok;
        false -> io:format("Hace falta ~s%~n", [Minimum]), halt(1)
    end.

measure(Package) ->
    {ok, Root} = file:get_cwd(),
    ok = file:set_cwd(Package),
    Libs = filelib:wildcard("build/dev/erlang/*/ebin"),
    Paths = [filename:absname(L) || L <- Libs],
    ok = code:add_pathsa(Paths),
    Name = "botica_" ++ Package,
    {ok, _} = application:ensure_all_started(list_to_atom(Name)),
    Ebin = filename:join(["build", "dev", "erlang", Name, "ebin"]),
    Beams = filelib:wildcard(filename:join(Ebin, "*.beam")),
    Modules = [list_to_atom(filename:basename(B, ".beam")) || B <- Beams],
    Tests = [M || M <- Modules, is_test(M)],
    Own = [{M, B} || {M, B} <- lists:zip(Modules, Beams), not is_test(M), not generated(M)],
    {ok, _} = cover:start(),
    [{ok, M} = cover:compile_beam(B) || {M, B} <- Own],
    ok = eunit:test(Tests, [no_tty]),
    io:format("~n~s~n", [Package]),
    Result = lists:foldl(
        fun({M, _}, {Cs, Ms}) ->
            {ok, {M, {C, N}}} = cover:analyse(M, coverage, module),
            io:format("  ~6.1f%  ~s~n", [percent(C, N), M]),
            {Cs + C, Ms + N}
        end,
        {0, 0},
        Own
    ),
    cover:stop(),
    [code:del_path(P) || P <- Paths],
    [begin code:purge(M), code:delete(M) end || M <- Modules],
    ok = file:set_cwd(Root),
    Result.

is_test(Module) -> lists:suffix("_test", atom_to_list(Module)).

%% Módulos de apoyo de las pruebas y el arranque que genera el compilador.
generated(Module) ->
    lists:member(Module, [support, log_test_ffi, http_test_ffi]) orelse lists:prefix("botica_server@@", atom_to_list(Module))
        orelse lists:prefix("botica_core@@", atom_to_list(Module)).

percent(0, 0) -> 100.0;
percent(Covered, Missed) -> 100 * Covered / (Covered + Missed).
