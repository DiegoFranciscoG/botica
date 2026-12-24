"""Dibuja el mueble de botica en 3D con Blender (módulo bpy).

Uso:
    python art/botica.py casillero --nivel 40 --salida salida/40.png
    python art/botica.py casillero --nivel sin-dato --salida salida/sin-dato.png
    python art/botica.py portada --formato ancho --salida salida/portada.png
    python art/botica.py portada --formato alto --salida salida/portada-alta.png

Un casillero es una pieza que encaja con sus vecinas: la cámara es ortográfica y el corte
cae siempre en la mitad de la tabla, así 24 imágenes sueltas forman un solo mueble.
"""

import argparse
import math
import random
import sys
import tempfile
from pathlib import Path

import bpy
from mathutils import Euler, Vector
from PIL import Image, ImageDraw, ImageFont

AQUI = Path(__file__).parent
LETRA = AQUI / "letra" / "IMFellDoublePicaSC.ttf"

VERDE = (0.012, 0.062, 0.045)
VERDE_FONDO = (0.007, 0.036, 0.027)
PORCELANA = (0.80, 0.815, 0.79)
COBALTO = (0.004, 0.026, 0.22)

ANCHO, ALTO, HONDO, TABLA = 1.0, 1.16, 0.62, 0.05
INCLINACION = math.radians(11)


# ---------------------------------------------------------------- materiales


def material(nombre, color, rugoso=0.5, **extra):
    m = bpy.data.materials.new(nombre)
    m.use_nodes = True
    p = m.node_tree.nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value = (*color, 1)
    p.inputs["Roughness"].default_value = rugoso
    for clave, valor in extra.items():
        p.inputs[clave.replace("_", " ")].default_value = valor
    return m


def laca(nombre, color, vetas=1.0):
    """Madera pintada a mano: el brillo cambia con la brocha y el color no es parejo."""
    m = material(nombre, color, 0.36, Coat_Weight=0.35, Coat_Roughness=0.22)
    nt = m.node_tree
    p = nt.nodes["Principled BSDF"]
    coord = nt.nodes.new("ShaderNodeTexCoord")
    mapa = nt.nodes.new("ShaderNodeMapping")
    mapa.inputs["Scale"].default_value = (1.4 * vetas, 9 * vetas, 9 * vetas)
    ruido = nt.nodes.new("ShaderNodeTexNoise")
    ruido.inputs["Scale"].default_value = 3.2
    ruido.inputs["Detail"].default_value = 8
    ruido.inputs["Roughness"].default_value = 0.62
    nt.links.new(coord.outputs["Object"], mapa.inputs["Vector"])
    nt.links.new(mapa.outputs["Vector"], ruido.inputs["Vector"])
    rampa = nt.nodes.new("ShaderNodeValToRGB")
    rampa.color_ramp.elements[0].position = 0.3
    rampa.color_ramp.elements[1].position = 0.75
    rampa.color_ramp.elements[0].color = (*[c * 0.62 for c in color], 1)
    rampa.color_ramp.elements[1].color = (*[min(1, c * 1.5) for c in color], 1)
    nt.links.new(ruido.outputs["Fac"], rampa.inputs["Fac"])
    nt.links.new(rampa.outputs["Color"], p.inputs["Base Color"])
    relieve = nt.nodes.new("ShaderNodeBump")
    relieve.inputs["Strength"].default_value = 0.16
    relieve.inputs["Distance"].default_value = 0.01
    nt.links.new(ruido.outputs["Fac"], relieve.inputs["Height"])
    nt.links.new(relieve.outputs["Normal"], p.inputs["Normal"])
    return m


def tabla_con_polvo(huellas, radio):
    """Polvo sobre la tabla, menos donde estuvo un frasco: queda el círculo limpio."""
    m = laca("tabla con polvo", VERDE)
    nt = m.node_tree
    p = nt.nodes["Principled BSDF"]
    base = p.inputs["Base Color"].links[0].from_socket
    pos = nt.nodes.new("ShaderNodeNewGeometry")
    limpio = None
    for x, y in huellas:
        resta = nt.nodes.new("ShaderNodeVectorMath")
        resta.operation = "SUBTRACT"
        resta.inputs[1].default_value = (x, y, 0)
        plano = nt.nodes.new("ShaderNodeVectorMath")
        plano.operation = "MULTIPLY"
        plano.inputs[1].default_value = (1, 1, 0)
        largo = nt.nodes.new("ShaderNodeVectorMath")
        largo.operation = "LENGTH"
        nt.links.new(pos.outputs["Position"], resta.inputs[0])
        nt.links.new(resta.outputs["Vector"], plano.inputs[0])
        nt.links.new(plano.outputs["Vector"], largo.inputs[0])
        paso = nt.nodes.new("ShaderNodeMapRange")
        paso.inputs["From Min"].default_value = radio * 0.985
        paso.inputs["From Max"].default_value = radio * 1.05
        nt.links.new(largo.outputs["Value"], paso.inputs["Value"])
        if limpio is None:
            limpio = paso.outputs["Result"]
        else:
            junta = nt.nodes.new("ShaderNodeMath")
            junta.operation = "MINIMUM"
            nt.links.new(limpio, junta.inputs[0])
            nt.links.new(paso.outputs["Result"], junta.inputs[1])
            limpio = junta.outputs["Value"]
    grano = nt.nodes.new("ShaderNodeTexNoise")
    grano.inputs["Scale"].default_value = 7
    grano.inputs["Detail"].default_value = 9
    nt.links.new(pos.outputs["Position"], grano.inputs["Vector"])
    fuerza = nt.nodes.new("ShaderNodeMapRange")
    fuerza.inputs["From Min"].default_value = 0.3
    fuerza.inputs["From Max"].default_value = 0.75
    fuerza.inputs["To Min"].default_value = 0.12
    fuerza.inputs["To Max"].default_value = 0.5
    nt.links.new(grano.outputs["Fac"], fuerza.inputs["Value"])
    polvo = nt.nodes.new("ShaderNodeMath")
    polvo.operation = "MULTIPLY"
    nt.links.new(fuerza.outputs["Result"], polvo.inputs[0])
    nt.links.new(limpio, polvo.inputs[1])
    mezcla = nt.nodes.new("ShaderNodeMix")
    mezcla.data_type = "RGBA"
    mezcla.inputs["B"].default_value = (0.42, 0.40, 0.35, 1)
    nt.links.new(polvo.outputs["Value"], mezcla.inputs["Factor"])
    nt.links.new(base, mezcla.inputs["A"])
    nt.links.new(mezcla.outputs["Result"], p.inputs["Base Color"])
    mate = nt.nodes.new("ShaderNodeMapRange")
    mate.inputs["To Min"].default_value = 0.3
    mate.inputs["To Max"].default_value = 0.95
    nt.links.new(polvo.outputs["Value"], mate.inputs["Value"])
    nt.links.new(mate.outputs["Result"], p.inputs["Roughness"])
    p.inputs["Coat Weight"].default_value = 0.0
    return m


def vidrio():
    m = material("vidrio", (0.93, 0.985, 0.965), 0.015, Transmission_Weight=1.0, IOR=1.46)
    # La sombra del vidrio deja pasar luz; sin esto el interior sale negro.
    nt = m.node_tree
    salida = nt.nodes["Material Output"]
    principal = nt.nodes["Principled BSDF"]
    rayo = nt.nodes.new("ShaderNodeLightPath")
    claro = nt.nodes.new("ShaderNodeBsdfTransparent")
    claro.inputs["Color"].default_value = (0.90, 0.96, 0.94, 1)
    mezcla = nt.nodes.new("ShaderNodeMixShader")
    nt.links.new(rayo.outputs["Is Shadow Ray"], mezcla.inputs["Fac"])
    nt.links.new(principal.outputs["BSDF"], mezcla.inputs[1])
    nt.links.new(claro.outputs["BSDF"], mezcla.inputs[2])
    nt.links.new(mezcla.outputs["Shader"], salida.inputs["Surface"])
    return m


# ---------------------------------------------------------------- formas


def objeto(nombre, verts, caras, mat, suave=False):
    malla = bpy.data.meshes.new(nombre)
    malla.from_pydata(verts, [], caras)
    malla.update()
    o = bpy.data.objects.new(nombre, malla)
    bpy.context.collection.objects.link(o)
    o.data.materials.append(mat)
    if suave:
        malla.polygons.foreach_set("use_smooth", [True] * len(malla.polygons))
    return o


def caja(nombre, centro, medida, mat, bisel=0.006):
    x, y, z = (m / 2 for m in medida)
    verts = [(sx * x, sy * y, sz * z) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
    caras = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    o = objeto(nombre, verts, caras, mat)
    o.location = centro
    if bisel:
        b = o.modifiers.new("bisel", "BEVEL")
        b.width = bisel
        b.segments = 3
    return o


def torno(nombre, perfil, mat, pasos=96, uv=None):
    """Gira un perfil (radio, altura) sobre el eje vertical."""
    verts, caras = [], []
    n = len(perfil)
    for i in range(pasos):
        a = 2 * math.pi * i / pasos
        verts += [(r * math.cos(a), r * math.sin(a), h) for r, h in perfil]
    for i in range(pasos):
        j = (i + 1) % pasos
        caras += [(i * n + k, j * n + k, j * n + k + 1, i * n + k + 1) for k in range(n - 1)]
    o = objeto(nombre, verts, caras, mat, suave=True)
    if uv:
        capa = o.data.uv_layers.new(name="uv")
        bajo, alto = uv
        for cara in o.data.polygons:
            paso = cara.index // (n - 1)
            for lazo in cara.loop_indices:
                v = o.data.loops[lazo].vertex_index
                fila, k = divmod(v, n)
                u = (fila if not (paso == pasos - 1 and fila == 0) else pasos) / pasos
                capa.data[lazo].uv = (u, (perfil[k][1] - bajo) / (alto - bajo))
    return o


def curva(puntos, pasos=8):
    """Suaviza un perfil con Catmull-Rom."""
    p = [puntos[0], *puntos, puntos[-1]]
    fuera = []
    for i in range(1, len(p) - 2):
        for s in range(pasos):
            t = s / pasos
            fuera.append(
                tuple(
                    0.5
                    * (
                        2 * p[i][d]
                        + (p[i + 1][d] - p[i - 1][d]) * t
                        + (2 * p[i - 1][d] - 5 * p[i][d] + 4 * p[i + 1][d] - p[i + 2][d]) * t * t
                        + (3 * p[i][d] - p[i - 1][d] - 3 * p[i + 1][d] + p[i + 2][d]) * t**3
                    )
                    for d in (0, 1)
                )
            )
    return [*fuera, p[-2]]


# ---------------------------------------------------------------- frasco de vidrio


R, H = 0.285, 0.66


def frasco(donde, nivel, semilla):
    v = vidrio()
    afuera = [(0, 0), (0.24, 0), (R, 0.03), (R, 0.5), (0.262, 0.575), (0.2, 0.615), (0.196, H)]
    borde = [(0.222, H + 0.004), (0.222, H + 0.028), (0.18, H + 0.03)]
    adentro = [(0.176, H), (0.178, 0.615), (0.24, 0.565), (R - 0.018, 0.495), (R - 0.018, 0.045)]
    fondo = [(0.225, 0.026), (0, 0.026)]
    piezas = [torno("frasco", [*afuera, *borde, *adentro, *fondo], v)]
    tapa = [(0, H - 0.045), (0.165, H - 0.045), (0.172, H + 0.034), (0.226, H + 0.036)]
    tapa += [(0.23, H + 0.052), (0.2, H + 0.072), (0.06, H + 0.088), (0.045, H + 0.105)]
    tapa += [(0.074, H + 0.135), (0.08, H + 0.16), (0.058, H + 0.19), (0, H + 0.197)]
    piezas.append(torno("tapa", tapa, v))
    for o in piezas:
        o.location = donde
    pastillas(donde, nivel, semilla)


def pastillas(donde, nivel, semilla):
    """Llena el frasco hasta `nivel` (0 a 100) con pastillas ranuradas."""
    if nivel <= 0:
        return
    azar = random.Random(semilla)
    blanco = material("pastilla", (0.83, 0.82, 0.79), 0.62, Subsurface_Weight=0.08)
    r, g = 0.05, 0.021
    perfil = [(0, -g / 2 - 0.005), (r * 0.82, -g / 2), (r, -g / 4), (r, g / 4)]
    perfil += [(r * 0.82, g / 2), (0, g / 2 + 0.005)]
    molde = torno("pastilla", perfil, blanco, pasos=28)
    ranura = caja("ranura", (0, 0, g / 2 + 0.005), (r * 2.2, 0.0065, 0.007), blanco, 0)
    corte = molde.modifiers.new("ranura", "BOOLEAN")
    corte.object = ranura
    corte.solver = "EXACT"
    malla = bpy.data.meshes.new_from_object(molde.evaluated_get(bpy.context.evaluated_depsgraph_get()))
    for o in (molde, ranura):
        bpy.data.objects.remove(o)
    tope = 0.036 + (0.53 - 0.036) * nivel / 100
    if tope > 0.12:
        # Relleno opaco: solo se dibujan las pastillas que se alcanzan a ver.
        centro = torno(
            "relleno", [(0, 0.03), (R - 0.10, 0.03), (R - 0.10, tope - 0.05), (0, tope - 0.05)], blanco
        )
        centro.location = donde
    z = 0.044
    while z < tope:
        interior = R - 0.022 if z < 0.49 else R - 0.022 - (z - 0.49) * 0.55
        arriba = z > tope - 0.05
        puestos = []
        for _ in range(420):
            a, d = azar.uniform(0, 2 * math.pi), (interior - r * 0.96) * math.sqrt(azar.random())
            x, y = d * math.cos(a), d * math.sin(a)
            if all((x - q) ** 2 + (y - w) ** 2 > (r * 1.4) ** 2 for q, w in puestos):
                puestos.append((x, y))
        for x, y in puestos:
            cerca = math.hypot(x, y) > interior - r * 1.6
            if not (arriba or cerca):
                continue
            o = bpy.data.objects.new("pastilla", malla)
            bpy.context.collection.objects.link(o)
            giro = 0.85 if cerca and not arriba else 0.42
            o.rotation_euler = Euler(
                (azar.uniform(-giro, giro), azar.uniform(-giro, giro), azar.uniform(0, 6.28))
            )
            o.location = Vector(donde) + Vector((x, y, z + azar.uniform(-0.009, 0.009)))
        z += 0.022


# ---------------------------------------------------------------- tarro de porcelana


def rotulo(texto, semilla):
    """Pinta el rótulo de un tarro: cinta, ramas y el nombre, con pulso de mano."""
    azar = random.Random(semilla)
    w, h = 3000, 1100
    img = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(img)
    cx, cy = w // 2, 560
    medio = 520
    letra = 190
    while True:
        f = ImageFont.truetype(str(LETRA), letra)
        ancho = d.textlength(texto, font=f)
        if ancho < medio * 2 - 130:
            break
        letra -= 4
    for y in (cy - 165, cy + 165):
        pts = [
            (x, y + 7 * math.sin(x / 90) + azar.uniform(-1.5, 1.5)) for x in range(cx - medio, cx + medio, 12)
        ]
        d.line(pts, fill=255, width=13)
    for lado in (-1, 1):
        x0 = cx + lado * medio
        d.line([(x0, cy - 165), (x0 + lado * 60, cy), (x0, cy + 165)], fill=255, width=13, joint="curve")
    d.text((cx, cy + 4), texto, font=f, fill=255, anchor="mm")
    for arriba in (-1, 1):
        y0 = cy + arriba * 250
        for lado in (-1, 1):
            for i in range(9):
                t = i / 8
                x = cx + lado * (50 + 380 * t)
                y = y0 + arriba * 62 * math.sin(t * math.pi * 0.62)
                largo = 92 - 34 * t
                ang = math.radians(28 + 26 * t) * (1 if i % 2 else -1)
                px, py = x + lado * largo * math.cos(ang), y + largo * math.sin(ang)
                d.polygon(
                    [
                        (x, y),
                        ((x + px) / 2 - 17, (y + py) / 2 - 17),
                        (px, py),
                        ((x + px) / 2 + 17, (y + py) / 2 + 17),
                    ],
                    fill=235,
                )
            d.line(
                [
                    (cx + lado * (30 + 400 * s / 20), y0 + arriba * 62 * math.sin(s / 20 * math.pi * 0.62))
                    for s in range(21)
                ],
                fill=255,
                width=8,
            )
        d.ellipse([cx - 26, y0 - 26, cx + 26, y0 + 26], fill=255)
    for y, g in ((60, 20), (105, 9), (h - 60, 20), (h - 105, 9)):
        d.line([(0, y), (w, y)], fill=255, width=g)
    ruta = Path(tempfile.mkdtemp()) / "rotulo.png"
    img.save(ruta)
    return str(ruta)


def porcelana(texto, semilla):
    m = material("porcelana", PORCELANA, 0.16, Coat_Weight=0.8, Coat_Roughness=0.05, Subsurface_Weight=0.05)
    nt = m.node_tree
    p = nt.nodes["Principled BSDF"]
    foto = nt.nodes.new("ShaderNodeTexImage")
    foto.image = bpy.data.images.load(rotulo(texto, semilla))
    foto.image.colorspace_settings.name = "Non-Color"
    agua = nt.nodes.new("ShaderNodeTexNoise")
    agua.inputs["Scale"].default_value = 11
    agua.inputs["Detail"].default_value = 5
    fuerza = nt.nodes.new("ShaderNodeMapRange")
    fuerza.inputs["To Min"].default_value = 0.62
    fuerza.inputs["To Max"].default_value = 1.05
    nt.links.new(agua.outputs["Fac"], fuerza.inputs["Value"])
    tinta = nt.nodes.new("ShaderNodeMath")
    tinta.operation = "MULTIPLY"
    nt.links.new(foto.outputs["Color"], tinta.inputs[0])
    nt.links.new(fuerza.outputs["Result"], tinta.inputs[1])
    mezcla = nt.nodes.new("ShaderNodeMix")
    mezcla.data_type = "RGBA"
    mezcla.inputs["A"].default_value = (*PORCELANA, 1)
    mezcla.inputs["B"].default_value = (*COBALTO, 1)
    nt.links.new(tinta.outputs["Value"], mezcla.inputs["Factor"])
    nt.links.new(mezcla.outputs["Result"], p.inputs["Base Color"])
    return m


def tarro(donde, texto, semilla, escala=1.0, giro=0.0):
    m = porcelana(texto, semilla)
    cuerpo = curva(
        [
            (0.262, 0.012),
            (0.278, 0.05),
            (0.262, 0.16),
            (0.25, 0.36),
            (0.256, 0.56),
            (0.276, 0.68),
            (0.272, 0.735),
        ]
    )
    perfil = [(0, 0), (0.235, 0), *cuerpo, (0.215, 0.76), (0.212, 0.80), (0.226, 0.806)]
    o = torno("tarro", perfil, m, uv=(0.03, 0.735))
    liso = material("porcelana lisa", PORCELANA, 0.16, Coat_Weight=0.8, Coat_Roughness=0.05)
    tapa = curva(
        [
            (0.24, 0.808),
            (0.246, 0.826),
            (0.21, 0.862),
            (0.1, 0.89),
            (0.045, 0.902),
            (0.04, 0.925),
            (0.062, 0.952),
            (0.056, 0.985),
            (0.0, 1.0),
        ]
    )
    t = torno("tapa", [(0, 0.806), *tapa], liso)
    filo = torno(
        "filo",
        [(0.2465, 0.822), (0.2478, 0.829), (0.2445, 0.836)],
        material("cobalto", COBALTO, 0.2, Coat_Weight=0.8),
    )
    for x in (o, t, filo):
        x.location = donde
        x.scale = (escala,) * 3
        # La costura del rótulo queda atrás; el centro mira a la cámara (−Y).
        x.rotation_euler = (0, 0, math.radians(90) + giro)


# ---------------------------------------------------------------- mueble, luz y cámara


def casillas(columnas, filas, mat, mat_fondo, mat_piso=None):
    """Tablas verticales y horizontales compartidas, con el fondo un poco más oscuro."""
    x0, x1 = columnas
    z0, z1 = filas
    largo_x, largo_z = (x1 - x0) * ANCHO, (z1 - z0) * ALTO
    for i in range(x0, x1 + 1):
        caja(
            "vertical", ((i - 0.5) * ANCHO, HONDO / 2, z0 * ALTO + largo_z / 2), (TABLA, HONDO, largo_z), mat
        )
    for k in range(z0, z1 + 1):
        caja(
            "tabla",
            (((x0 + x1) / 2 - 0.5) * ANCHO, HONDO / 2 - 0.006, k * ALTO),
            (largo_x, HONDO + 0.012, TABLA),
            mat_piso or mat,
        )
    caja(
        "fondo",
        (((x0 + x1) / 2 - 0.5) * ANCHO, HONDO, z0 * ALTO + largo_z / 2),
        (largo_x, 0.03, largo_z),
        mat_fondo,
        0,
    )


def luz(donde, mira, fuerza, medida, color=(1, 1, 1)):
    d = bpy.data.lights.new("luz", "AREA")
    d.energy = fuerza
    d.size = medida
    d.color = color
    o = bpy.data.objects.new("luz", d)
    o.location = donde
    o.rotation_euler = (Vector(mira) - Vector(donde)).to_track_quat("-Z", "Y").to_euler()
    bpy.context.collection.objects.link(o)


def escena(ancho, alto, muestras, mundo=0.25):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    s.render.engine = "CYCLES"
    s.cycles.device = "CPU"
    s.cycles.samples = muestras
    s.cycles.use_adaptive_sampling = True
    s.cycles.adaptive_threshold = 0.03
    s.cycles.use_denoising = True
    s.cycles.max_bounces = 14
    s.cycles.transmission_bounces = 12
    s.cycles.caustics_reflective = False
    s.cycles.caustics_refractive = False
    s.render.resolution_x, s.render.resolution_y = ancho, alto
    s.view_settings.view_transform = "AgX"
    s.view_settings.look = "AgX - Medium High Contrast"
    s.world = bpy.data.worlds.new("mundo")
    s.world.use_nodes = True
    fondo = s.world.node_tree.nodes["Background"]
    fondo.inputs["Color"].default_value = (0.70, 0.86, 0.82, 1)
    fondo.inputs["Strength"].default_value = mundo
    return s


def dibujar(s, salida):
    s.render.image_settings.file_format = "PNG"
    s.render.filepath = str(Path(salida).resolve())
    bpy.ops.render.render(write_still=True)


def casillero(nivel, salida, ancho=420, muestras=96):
    paso = ALTO * math.cos(INCLINACION)
    s = escena(ancho, round(ancho * paso / ANCHO), muestras, 0.3)
    s.view_settings.exposure = 0.55
    madera, fondo = laca("laca", VERDE), laca("laca del fondo", VERDE_FONDO)
    casillas((-1, 2), (-1, 2), madera, fondo)
    piso = TABLA / 2
    if nivel == "sin-dato":
        etiqueta_en_blanco((0, 0.2, piso))
    else:
        frasco((0, 0.3, piso), float(nivel), 7)
    luz((-1.5, -2.4, 2.9), (0, 0.3, 0.5), 105, 1.2, (1, 0.95, 0.87))
    luz((2.0, -2.2, 0.8), (0, 0.3, 0.5), 16, 1.6, (0.8, 0.95, 1))
    cam = bpy.data.cameras.new("camara")
    cam.type = "ORTHO"
    cam.sensor_fit = "HORIZONTAL"
    cam.ortho_scale = ANCHO
    o = bpy.data.objects.new("camara", cam)
    centro = Vector((0, 0, ALTO / 2))
    mira = Vector((0, math.cos(INCLINACION), -math.sin(INCLINACION)))
    o.location = centro - mira * 6
    o.rotation_euler = mira.to_track_quat("-Z", "Y").to_euler()
    bpy.context.collection.objects.link(o)
    s.camera = o
    dibujar(s, salida)


def etiqueta_en_blanco(donde):
    papel = material("papel", (0.72, 0.69, 0.60), 0.9)
    o = caja("papel", (donde[0], donde[1] + 0.1, donde[2] + 0.115), (0.36, 0.003, 0.22), papel, 0)
    o.rotation_euler = (math.radians(-14), 0, math.radians(4))


NOMBRES = ["Losartán", "Metformina", "Enalapril", "Amoxicilina", "Omeprazol", "Gabapentina", "Furosemida"]
NOMBRES += [
    "Levotiroxina",
    "Salbutamol",
    "Carbamazepina",
    "Ibuprofeno",
    "Prednisona",
    "Loratadina",
    "Aciclovir",
]
NOMBRES += ["Clotrimazol", "Simvastatina", "Diclofenaco", "Amlodipina"]


def portada(formato, salida, ancho=None, muestras=96):
    ancha = formato == "ancho"
    px = ancho or (2400 if ancha else 1080)
    s = escena(px, round(px * (0.5625 if ancha else 1.72)), muestras, 0.10)
    s.view_settings.exposure = 0.35
    paso, alto_repisa, fondo_y = 0.72, 1.34, 0.86
    madera, fondo = laca("laca", VERDE, 0.6), laca("laca del fondo", VERDE_FONDO, 0.5)
    filas = range(-1, 3)
    if ancha:
        hueco = {(0, i) for i in range(-4, 1)}
        huellas = [(i * paso, 0.36) for i in range(-4, 1)]
        columnas = range(-7, 8)
    else:
        hueco = {(0, i) for i in range(-3, 4)}
        huellas = [(i * paso, 0.36) for i in (-1, 0, 1)]
        columnas = range(-3, 4)
    polvo = tabla_con_polvo(huellas, 0.262)
    for k in filas:
        z = k * alto_repisa
        caja("repisa", (0, fondo_y / 2, z), (14, fondo_y, 0.075), polvo if k == 0 else madera, 0.012)
        caja("moldura", (0, -0.012, z - 0.055), (14, 0.045, 0.06), madera, 0.014)
    caja("fondo", (0, fondo_y, 0.6), (14, 0.04, 9), fondo, 0)
    azar = random.Random(21)
    n = 0
    for k in filas:
        for i in columnas:
            if (k, i) in hueco:
                continue
            x = i * paso + azar.uniform(-0.03, 0.03)
            tarro(
                (x, 0.36 + azar.uniform(-0.03, 0.03), k * alto_repisa + 0.0375),
                NOMBRES[n % len(NOMBRES)],
                n,
                1.0,
                azar.uniform(-0.12, 0.12),
            )
            n += 1
    foco = (-1.45, 0.4, 0.3) if ancha else (0, 0.4, 0.3)
    luz((foco[0] - 1.6, -2.6, 3.4), foco, 150, 0.7, (1, 0.93, 0.82))
    luz((3.8, -3.0, 1.6), (1.6, 0.3, 0.6), 60, 1.8, (0.86, 0.96, 1))
    cam = bpy.data.cameras.new("camara")
    cam.lens = 50 if ancha else 58
    cam.sensor_fit = "HORIZONTAL"
    o = bpy.data.objects.new("camara", cam)
    centro = Vector((-0.1, 0.35, 0.62) if ancha else (0, 0.35, 0.60))
    o.location = centro + Vector((0, -6.6 if ancha else -4.2, 0.42))
    o.rotation_euler = (centro - o.location).to_track_quat("-Z", "Y").to_euler()
    cam.dof.use_dof = True
    cam.dof.focus_distance = (Vector((0, 0.1, 0.5)) - o.location).length
    cam.dof.aperture_fstop = 5.6
    bpy.context.collection.objects.link(o)
    s.camera = o
    dibujar(s, salida)


def principal():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("pieza", choices=["casillero", "portada"])
    p.add_argument("--nivel", default="40")
    p.add_argument("--formato", choices=["ancho", "alto"], default="ancho")
    p.add_argument("--ancho", type=int)
    p.add_argument("--muestras", type=int, default=96)
    p.add_argument("--salida", required=True)
    a = p.parse_args()
    Path(a.salida).parent.mkdir(parents=True, exist_ok=True)
    if a.pieza == "casillero":
        casillero(a.nivel, a.salida, a.ancho or 420, a.muestras)
    else:
        portada(a.formato, a.salida, a.ancho, a.muestras)


if __name__ == "__main__":
    sys.exit(principal())
