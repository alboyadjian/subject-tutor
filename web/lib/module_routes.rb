# frozen_string_literal: true

require_relative 'module_action_helpers'
require_relative 'module_helpers'
require_relative 'shared_module_helpers'

module ModuleRoutes
  def self.registered(app)
    app.helpers ModuleHelpers
    app.helpers ModuleActionHelpers
    app.helpers SharedModuleHelpers
    register_read_routes(app)
    register_write_routes(app)
  end

  def self.register_read_routes(app)
    app.get('/modules/new') { handle_module_new }
    app.get('/modules/:id') { handle_module_show }
    app.get('/modules/:id/status') { handle_module_status }
    app.get('/modules/:id/map') { handle_map_show }
  end

  def self.register_write_routes(app)
    app.post('/subjects') { handle_subject_create }
    app.post('/modules') { handle_module_create }
    app.post('/modules/:id/materials/presign') { handle_presign_upload }
    app.post('/modules/:id/materials/:material_id/uploaded') { handle_mark_uploaded }
    app.post('/modules/:id/notes') { handle_add_note }
    app.post('/modules/:id/ingest') { handle_start_ingest }
    app.post('/modules/:id/join') { handle_module_join }
    app.post('/modules/:id/start-diagnostic') { handle_start_diagnostic }
  end
end
