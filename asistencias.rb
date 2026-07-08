require "net/http"
require "json"
require "uri"
require "cgi"
require "time"

BASE_URL = "https://services.moklabs.dev/api/v1"
LIMIT = 100 
DESDE = Time.utc(2024, 11, 11, 0, 0, 0).to_i
HASTA = Time.utc(2024, 11, 17, 23, 59, 59).to_i

def get(path, params = {})
  uri = URI("#{BASE_URL}#{path}")
  uri.query = URI.encode_www_form(params) unless params.empty?
  respuesta = Net::HTTP.get_response(uri)
  raise "Error #{respuesta.code} al pedir #{uri}" unless respuesta.code == "200"

  JSON.parse(respuesta.body)
end

def logs_del_servicio(service_id)
  logs = []
  desde = DESDE

  loop do
    pagina = get("/analog_services/#{service_id}/assistance_logs",
                 from: desde, to: HASTA, limit: LIMIT)
    logs.concat(pagina)
    break if pagina.size < LIMIT 

    desde = pagina.last["timestamp"] + 1 
  end

  logs
end

# Una asistencia se completo si paso por todos los estados
def exitosa?(logs)
  created = logs.find { |l| l["status"] == "created" }
  pending = logs.find { |l| l["status"] == "pending" }
  completed = logs.find { |l| l["status"] == "completed" }
  return false unless created && pending && completed

  created["timestamp"] <= pending["timestamp"] &&
    pending["timestamp"] <= completed["timestamp"]
end

servicios = get("/analog_services")

resultados = servicios.map do |servicio|
  logs = logs_del_servicio(servicio["service_id"])
  asistencias = logs.group_by { |l| l["assistance_id"] }
  exitosas = asistencias.count { |_id, sus_logs| exitosa?(sus_logs) }

  { nombre: servicio["name"], service_id: servicio["service_id"], exitosas: exitosas }
end

# orden de mayor a menor cantidad de asistencias exitosas
resultados.sort_by! { |r| -r[:exitosas] }

filas = resultados.map do |r|
  "<tr><td>#{CGI.escapeHTML(r[:nombre].to_s)}</td>" \
    "<td>#{CGI.escapeHTML(r[:service_id].to_s)}</td>" \
    "<td class=\"num\">#{r[:exitosas]}</td></tr>"
end.join("\n")

html = <<~HTML
  <!DOCTYPE html>
  <html lang="es">
  <head>
    <meta charset="utf-8">
    <title>Asistencias finalizadas exitosamente</title>
    <style>
      body { font-family: Arial, sans-serif; margin: 40px; }
      table { border-collapse: collapse; margin-top: 16px; }
      th, td { border: 1px solid #ccc; padding: 6px 12px; }
      th { background: #f2f2f2; text-align: left; }
      td.num { text-align: right; }
    </style>
  </head>
  <body>
    <h1>Asistencias finalizadas exitosamente (2024-11-11 a 2024-11-17)</h1>
    <table>
      <tr><th>Servicio</th><th>service_id</th><th>Asistencias exitosas</th></tr>
      #{filas}
    </table>
  </body>
  </html>
HTML

File.write("asistencias.html", html)
puts "Listo: asistencias.html"
