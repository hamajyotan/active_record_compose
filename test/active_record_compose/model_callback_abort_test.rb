# frozen_string_literal: true

require "test_helper"

class ActiveRecordCompose::ModelCallbackAbortTest < ActiveSupport::TestCase
  class CallbackWithAbort < ActiveRecordCompose::Model
    def initialize(account = Account.new)
      @account = account
      super()
      models << account
    end

    attribute :throw_flag, :boolean, default: false
    attribute :after_save_called, :boolean, default: false
    attribute :after_rollback_called, :boolean, default: false

    delegate_attribute :name, :email, to: :account

    before_save do
      throw(:abort) if throw_flag
    end

    after_save { self.after_save_called = true }
    after_rollback { self.after_rollback_called = true }

    private

    attr_reader :account
  end

  test "when :abort is not thrown in the before hook, it should be saved normally" do
    model = CallbackWithAbort.new
    model.assign_attributes(name: "foo", email: "foo@example.com", throw_flag: false)

    assert_difference -> { Account.count } => 1 do
      assert { model.save }
    end
    assert { model.after_save_called }
  end

  test "when :abort is thrown in the before hook, the save must fail" do
    model = CallbackWithAbort.new
    model.assign_attributes(name: "foo", email: "foo@example.com", throw_flag: true)

    assert_no_changes -> { Account.count } do
      refute { model.save }
    end
    refute { model.after_save_called }
    refute { model.after_rollback_called }
  end

  test "when a model is reused and a subsequent save aborts in before_save, after_rollback is not fired" do
    model = CallbackWithAbort.new
    model.assign_attributes(name: "foo", email: "foo@example.com", throw_flag: false)

    assert { model.save }
    refute { model.after_rollback_called }

    model.throw_flag = true
    refute { model.save }
    refute { model.after_rollback_called }
  end

  test "when save fails after entering persistence (e.g. in after_save), after_rollback is fired" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(account = Account.new)
        super()
        models << account
      end

      attribute :after_rollback_called, :boolean, default: false

      after_save { raise ActiveRecord::Rollback }
      after_rollback { self.after_rollback_called = true }
    end

    model = klass.new(Account.new(name: "foo", email: "foo@example.com"))
    refute { model.save }
    assert { model.after_rollback_called }
  end

  test "when update aborts in before_save, after_rollback is not fired" do
    model = CallbackWithAbort.new
    assert_no_changes -> { Account.count } do
      refute { model.update(name: "foo", email: "foo@example.com", throw_flag: true) }
    end
    refute { model.after_save_called }
    refute { model.after_rollback_called }
  end

  test "when update fails after entering persistence (e.g. in after_save), after_rollback is fired" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(account = Account.new)
        @account = account
        super()
        models << account
      end

      attribute :after_rollback_called, :boolean, default: false
      delegate_attribute :name, :email, to: :account

      after_save { raise ActiveRecord::Rollback }
      after_rollback { self.after_rollback_called = true }

      private attr_reader :account
    end

    model = klass.new
    refute { model.update(name: "foo", email: "foo@example.com") }
    assert { model.after_rollback_called }
  end
end
