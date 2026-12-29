-- Data source of the web UI. The code stays loaded in the web server and is read
-- again when the file changes, so an update does not need a restart, which would sign users out.
local path = "/www/lua/webapp.lua"
local time = require("lfs").attributes(path, "modification")
local app = package.loaded.webapp
if not app or app.time ~= time then
  app = { run = dofile(path), time = time }
  package.loaded.webapp = app
end
app.run()
