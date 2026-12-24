-- Avisos inventados sobre hospitales inventados ("de Muestra"), para ver la página con vida.
-- Se puede correr las veces que haga falta: cada aviso tiene una huella fija y no se repite.
with visit (hospital, medicine, missing, partial, found) as (
    values
        ('mortino-023', 'losartan-solido-oral-50-mg', 5, 1, 0),
        ('mortino-023', 'insulina-humana-nph-accion-intermedia-liquido-parenteral-100-ui-ml', 3, 2, 1),
        ('tocte-034', 'paracetamol-solido-oral-500-mg', 6, 1, 1),
        ('taxo-033', 'salbutamol-liquido-para-inhalacion-0-1-mg-dosis', 4, 0, 1),
        ('taxo-033', 'enalapril-solido-oral-10-mg', 1, 0, 5),
        ('higo-016', 'metformina-solido-oral-850-mg', 2, 4, 1),
        -- Con dos avisos todavía no se muestra nada: falta uno más para confirmarlos.
        ('capuli-007', 'paracetamol-solido-oral-500-mg', 2, 0, 0),
        ('guaba-012', 'paracetamol-solido-oral-500-mg', 2, 0, 0)
), person as (
    select 'hospital-de-muestra-' || hospital as hospital, medicine, n,
           case when n <= missing then 'missing'
                when n <= missing + partial then 'partial'
                else 'found' end as outcome,
           (now() at time zone 'America/Guayaquil')::date - (n * 5 % 9) as visited_on
    from visit, generate_series(1, missing + partial + found) as n
)
insert into report (hospital_id, medicine_id, outcome, visited_on, reporter_key, origin_key)
select hospital, medicine, outcome, visited_on,
       sha256(convert_to('persona ' || n || ' ' || hospital || ' ' || medicine, 'UTF8')),
       sha256(convert_to('conexion ' || n || ' ' || hospital || ' ' || medicine, 'UTF8'))
from person
on conflict (hospital_id, medicine_id, reporter_key) do nothing;
