"""Compras públicas de medicinas del Ecuador, de los datos abiertos al boletín de botica."""

import os

# scikit-learn reparte el trabajo con OpenMP. En una máquina ocupada sus hilos esperan girando y
# un cálculo de un segundo tarda minutos; así esperan dormidos.
os.environ.setdefault("OMP_WAIT_POLICY", "PASSIVE")
