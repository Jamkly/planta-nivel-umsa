from pycomm3 import SLCDriver

with SLCDriver("192.168.1.30") as plc:
    dato = plc.read("I:0.6")  # sensor ultrasónico (cuentas crudas)

    if dato.error:
        print("Error de lectura:", dato.error)
    else:
        print("Sensor ultrasónico:", dato.value)