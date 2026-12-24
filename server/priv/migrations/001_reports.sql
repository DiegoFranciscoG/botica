-- Lista de lugares y medicinas que acepta un aviso. Se llena con el boletín al arrancar.
create table hospital (
    id   text primary key check (id ~ '^[a-z0-9-]{1,100}$'),
    name text not null
);

create table medicine (
    id   text primary key check (id ~ '^[a-z0-9-]{1,120}$'),
    name text not null
);

-- Un aviso: qué pasó en una visita. No hay nombre, cédula, correo, IP ni ubicación.
create table report (
    id           bigint generated always as identity primary key,
    hospital_id  text not null references hospital (id),
    medicine_id  text not null references medicine (id),
    outcome      text not null check (outcome in ('missing', 'partial', 'found')),
    visited_on   date not null,
    -- Huella que distingue a dos personas dentro de un mismo hospital y medicina, y nada más:
    -- la de la misma persona en otra medicina es distinta. Se borra a las tres semanas.
    reporter_key bytea check (octet_length(reporter_key) = 32),
    -- Lo mismo para la conexión desde la que llegó: desde una sola cuentan dos personas como mucho.
    origin_key   bytea check (octet_length(origin_key) = 32),
    created_on   date not null default current_date,
    check (visited_on <= created_on + 1)
);

create unique index report_once on report (hospital_id, medicine_id, reporter_key);
create index report_by_visit on report (visited_on);
