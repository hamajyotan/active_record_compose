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

  test "when save aborts in before_save inside an outer transaction that rolls back, after_rollback is not fired" do
    model = CallbackWithAbort.new
    model.assign_attributes(name: "foo", email: "foo@example.com", throw_flag: true)

    Account.transaction do
      refute { model.save }
      raise ActiveRecord::Rollback
    end

    refute { model.after_rollback_called }
  end

  test "when save! fails after entering persistence inside an outer transaction, after_rollback is fired" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(account = Account.new)
        super()
        models << account
      end

      attribute :after_rollback_called, :boolean, default: false

      after_save { raise "boom" }
      after_rollback { self.after_rollback_called = true }
    end

    model = klass.new(Account.new(name: "foo", email: "foo@example.com"))
    assert_raises(RuntimeError) do
      Account.transaction do
        model.save!
      end
    end

    assert { model.after_rollback_called }
  end

  test "when save! fails after entering persistence inside a savepoint transaction, after_rollback is fired" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(account = Account.new)
        super()
        models << account
      end

      attribute :after_rollback_called, :boolean, default: false

      after_save { raise "boom" }
      after_rollback { self.after_rollback_called = true }
    end

    model = klass.new(Account.new(name: "foo", email: "foo@example.com"))
    Account.transaction do
      assert_raises(RuntimeError) do
        Account.transaction(requires_new: true) do
          model.save!
        end
      end
    end

    assert { model.after_rollback_called }
  end

  test "when a nested compose model fails after entering persistence, both parent and child fire after_rollback" do
    child_class = Class.new(ActiveRecordCompose::Model) do
      def initialize(account)
        super()
        models << account
      end

      attribute :after_rollback_called, :boolean, default: false

      after_save { raise "boom" }
      after_rollback { self.after_rollback_called = true }
    end

    parent_class = Class.new(ActiveRecordCompose::Model) do
      def initialize(child)
        super()
        models << child
      end

      attribute :after_rollback_called, :boolean, default: false

      after_rollback { self.after_rollback_called = true }
    end

    child = child_class.new(Account.new(name: "foo", email: "foo@example.com"))
    parent = parent_class.new(child)

    assert_raises(RuntimeError) { parent.save! }
    assert { parent.after_rollback_called }
    assert { child.after_rollback_called }
  end

  test "when before_save or after_save raises ActiveRecord::Rollback, save! and update! raise RecordNotSaved" do
    %i[before_save after_save].each do |hook|
      klass = Class.new(ActiveRecordCompose::Model) do
        def initialize(account = Account.new)
          @account = account
          super()
          models << account
        end

        attribute :after_rollback_called, :boolean, default: false
        delegate_attribute :name, :email, to: :account

        send(hook) { raise ActiveRecord::Rollback }
        after_rollback { self.after_rollback_called = true }

        private attr_reader :account
      end

      save_account = Account.new(name: "foo", email: "#{hook}_save_bang@example.com")
      save_model = klass.new(save_account)
      assert_no_changes -> { Account.count } do
        error = assert_raises(ActiveRecord::RecordNotSaved) { save_model.save! }
        assert { error.record.equal?(save_model) }
      end
      assert { save_model.after_rollback_called == (hook == :after_save) }

      update_model = klass.new
      assert_no_changes -> { Account.count } do
        error = assert_raises(ActiveRecord::RecordNotSaved) do
          update_model.update!(name: "foo", email: "#{hook}_update_bang@example.com")
        end
        assert { error.record.equal?(update_model) }
      end
      assert { update_model.after_rollback_called == (hook == :after_save) }
    end
  end

  test "when before_commit raises ActiveRecord::Rollback, save! and update! raise RecordNotSaved and fire after_rollback" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(account = Account.new)
        @account = account
        super()
        models << account
      end

      attribute :after_commit_called, :boolean, default: false
      attribute :after_rollback_called, :boolean, default: false
      delegate_attribute :name, :email, to: :account

      before_commit { raise ActiveRecord::Rollback }
      after_commit { self.after_commit_called = true }
      after_rollback { self.after_rollback_called = true }

      private attr_reader :account
    end

    save_model = klass.new(Account.new(name: "foo", email: "bc_save_bang@example.com"))
    assert_no_changes -> { Account.count } do
      error = assert_raises(ActiveRecord::RecordNotSaved) { save_model.save! }
      assert { error.record.equal?(save_model) }
    end
    refute { save_model.after_commit_called }
    assert { save_model.after_rollback_called }

    update_model = klass.new
    assert_no_changes -> { Account.count } do
      error = assert_raises(ActiveRecord::RecordNotSaved) do
        update_model.update!(name: "foo", email: "bc_update_bang@example.com")
      end
      assert { error.record.equal?(update_model) }
    end
    refute { update_model.after_commit_called }
    assert { update_model.after_rollback_called }
  end

  test "when after_save raises ActiveRecord::Rollback inside an outer transaction, save! rolls back the outer transaction" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(account = Account.new)
        super()
        models << account
      end

      attribute :after_rollback_called, :boolean, default: false

      after_save { raise ActiveRecord::Rollback }
      after_rollback { self.after_rollback_called = true }
    end

    model = klass.new(Account.new(name: "foo", email: "outer_rb_save_bang@example.com"))
    assert_no_changes -> { Account.count } do
      assert_raises(ActiveRecord::RecordNotSaved) do
        Account.transaction do
          model.save!
        end
      end
    end
    assert { model.after_rollback_called }
  end
end
