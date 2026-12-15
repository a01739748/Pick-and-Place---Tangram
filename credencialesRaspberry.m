function r = credencialesRaspberry()
% Datos de conexión a la Raspberry Pi 5 (los mismos del Hardware Setup del blockset).
% NO compartas este archivo: contiene la contraseña.
r.ip         = '192.168.1.157';   % hostname -I en la Raspberry
r.usuario    = 'a01413199';             % usuario del sistema operativo de la Raspberry
r.contrasena = '<Space1403>';
r.dispositivo = '/dev/video0'; % la C170 (v4l2-ctl --list-devices)
% Red Wi-Fi RED_Tangram (la crea la Raspberry, ver ../raspberry/LEEME): la Raspberry
% siempre es 192.168.50.1 en esa red y sirve las fotos en el puerto 8080.
r.ipRedTangram = '192.168.50.1';
r.urlCamara    = 'http://192.168.50.1:8080';
end
