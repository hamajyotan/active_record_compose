# frozen_string_literal: true

require "rails"
require "active_record_compose"
require "active_record/railtie"

module ActiveRecordCompose
  class Railtie < Rails::Railtie
    initializer "active_record_compose.set_filter_attributes",
                after: :load_config_initializers,
                before: :eager_load! do |app|
      ActiveRecordCompose::Model.filter_attributes |= app.config.filter_parameters

      ActiveSupport.on_load(:active_record) do
        ActiveRecordCompose::Model.filter_attributes |= ActiveRecord::Base.filter_attributes
      end
    end
  end
end
