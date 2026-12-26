# frozen_string_literal: true

require "json"
require "open3"
require "rbconfig"
require "test_helper"

class ActiveRecordCompose::RailtieTest < ActiveSupport::TestCase
  test "filter_parameters are synced before ActiveRecord::Base is loaded and preserved by subclasses" do
    result = run_in_fresh_process(<<~RUBY)
      FakeApp.initialize!

      form_class = Class.new(ActiveRecordCompose::Model) do
        self.filter_attributes += %i[token]
        attribute :password, :string
        attribute :secret, :string
        attribute :token, :string
      end

      {
        ar_base_unloaded: !ActiveRecord.autoload?(:Base).nil?,
        filter_parameters_count: FakeApp.config.filter_parameters.size,
        missing_filters: (FakeApp.config.filter_parameters - ActiveRecordCompose::Model.filter_attributes).map { _1.to_s },
        has_initializer_filter: ActiveRecordCompose::Model.filter_attributes.include?(:secret),
        inspected: form_class.new(password: "pw", secret: "sec", token: "tok").inspect,
      }
    RUBY

    assert { result["ar_base_unloaded"] }
    assert { result["filter_parameters_count"] > 0 }
    assert { result["missing_filters"].empty? }
    assert { result["has_initializer_filter"] }
    assert { result["inspected"].include?("password: [FILTERED]") }
    assert { result["inspected"].include?("secret: [FILTERED]") }
    assert { result["inspected"].include?("token: [FILTERED]") }
  end

  test "ActiveRecord::Base.filter_attributes are synced when ActiveRecord::Base is loaded" do
    result = run_in_fresh_process(<<~RUBY)
      ActiveSupport.on_load(:active_record) do
        self.filter_attributes += %i[ar_only_secret]
      end

      FakeApp.initialize!
      ActiveRecord::Base

      {
        filter_attributes: ActiveRecordCompose::Model.filter_attributes.map { _1.to_s },
      }
    RUBY

    assert { result["filter_attributes"].include?("password") }
    assert { result["filter_attributes"].include?("secret") }
    assert { result["filter_attributes"].include?("ar_only_secret") }
  end

  private

  def run_in_fresh_process(script)
    lib_path = File.expand_path("../../lib", __dir__)
    test_path = File.expand_path("..", __dir__)
    full_script = <<~RUBY
      require "json"
      require "fake_app/application"

      FakeApp.config.logger = Logger.new(nil)
      result = begin
        #{script}
      end
      puts JSON.generate(result)
    RUBY
    stdout, stderr, status = Open3.capture3(RbConfig.ruby, "-I", lib_path, "-I", test_path, "-e", full_script)
    assert status.success?, "Subprocess failed:\nSTDOUT:\n#{stdout}\nSTDERR:\n#{stderr}"
    JSON.parse(stdout)
  end
end
