function d = leer_csv_lab4(archivo)
% LEER_CSV_LAB4  Lee un CSV del programa prueba_escalon.py.
%   d = leer_csv_lab4('datos/L4_escalon_20261006_121610.csv')
%   Devuelve: d.t [s], d.f [Hz] (frecuencia de salida del variador),
%             d.h [cm] (nivel ultrasonico), d.hp [cm] (nivel por presion),
%             d.I [A] (corriente), d.evento (celda de texto).
%   Funciona en MATLAB y en Octave.

fid = fopen(archivo, 'r');
if fid < 0
    error('No se pudo abrir %s', archivo);
end
cab = strsplit(strtrim(fgetl(fid)), ',');
col = @(nombre) find(strcmp(cab, nombre));
it = col('t_s'); ifo = col('f_salida_Hz'); ih = col('nivel_cm');
ihp = col('nivel_presion_cm'); ii = col('corriente_A'); iev = col('evento');

t = []; f = []; h = []; hp = []; I = []; ev = {};
linea = fgetl(fid);
while ischar(linea)
    c = strsplit(linea, ',');
    if numel(c) < numel(cab)
        c(end+1:numel(cab)) = {''};
    end
    t(end+1)  = num(c{it});   %#ok<AGROW>
    f(end+1)  = num(c{ifo});  %#ok<AGROW>
    h(end+1)  = num(c{ih});   %#ok<AGROW>
    hp(end+1) = num(c{ihp});  %#ok<AGROW>
    I(end+1)  = num(c{ii});   %#ok<AGROW>
    ev{end+1} = c{iev};       %#ok<AGROW>
    linea = fgetl(fid);
end
fclose(fid);

f(isnan(f)) = 0;
d.t = t(:); d.f = f(:); d.h = h(:); d.hp = hp(:); d.I = I(:); d.evento = ev(:);
[~, nombre] = fileparts(archivo);
d.nombre = nombre;
end

function x = num(s)
if isempty(s)
    x = NaN;
else
    x = str2double(s);
end
end
