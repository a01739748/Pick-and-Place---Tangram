function ts = credencialesThingSpeak()
% Datos del canal de ThingSpeak "PickAndPlace".
% NO compartas este archivo ni lo subas a un repositorio: con la llave de escritura
% cualquiera puede escribir en el canal. Si se filtra, regenérala en
% thingspeak.mathworks.com -> Channels -> PickAndPlace -> API Keys.
ts.canal     = 3601081;
ts.writeKey  = 'ZC4Y2L4579EK6HBZ';
ts.readKey   = 'L0AF5V0HYEP4O044';
end
