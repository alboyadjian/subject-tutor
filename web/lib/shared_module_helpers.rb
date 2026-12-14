# frozen_string_literal: true

require_relative '../services/shared_module_forker'

# Route handler for joining a shared Study group module.
module SharedModuleHelpers
  def handle_module_join
    require_signed_in!
    joined = SharedModuleForker.new(store: app_store).join!(
      account_id: current_account_id, source_module_id: params['id']
    )
    redirect "/modules/#{joined['module_id']}"
  rescue LearningModule::NotFoundError => e
    halt(404, error_body(404, e.message))
  rescue LearningModule::ForbiddenError => e
    halt(403, error_body(403, e.message))
  end
end
