# frozen_string_literal: true

require "test_helper"

class ActiveRecordCompose::MultipleDatabaseTest < ActiveSupport::TestCase
  PRIMARY_DB_MODEL = Account
  SECONDARY_DB_MODEL = SecondaryModel

  class ComposeModel < ActiveRecordCompose::Model
    def initialize(*__models)
      __models.each { models << _1 }
      super()
    end

    attribute :before_commit_calls, :integer, default: 0
    attribute :after_commit_calls, :integer, default: 0
    attribute :after_rollback_calls, :integer, default: 0

    before_commit { self.before_commit_calls += 1 }
    after_commit { self.after_commit_calls += 1 }
    after_rollback { self.after_rollback_calls += 1 }
  end

  class AutosaveAccount < ApplicationRecord
    self.table_name = "accounts"
    has_one :profile, class_name: "::Profile", foreign_key: :account_id, autosave: true
  end

  test "When the save is successful, all connections will be committed." do
    pri_1 = new_primary_model
    sec_1 = new_secondary_model
    sec_2 = new_secondary_model
    model = ComposeModel.new(pri_1, sec_1, sec_2)

    assert_difference -> { PRIMARY_DB_MODEL.count } => 1 do
      assert_difference -> { SECONDARY_DB_MODEL.count } => 2 do
        model.save!
      end
    end
  end

  test "When the save fails, any connections will be rolled back." do
    pri = new_primary_model.tap { _1.singleton_class.after_save { raise RuntimeError } }
    sec = new_secondary_model
    model = ComposeModel.new(pri, sec)

    assert_no_difference -> { PRIMARY_DB_MODEL.count } do
      assert_no_difference -> { SECONDARY_DB_MODEL.count } do
        model.save!
      rescue RuntimeError # do noghing.
      end
    end

    pri = new_primary_model
    sec = new_secondary_model.tap { _1.singleton_class.after_save { raise RuntimeError } }
    model = ComposeModel.new(pri, sec)

    assert_no_difference -> { PRIMARY_DB_MODEL.count } do
      assert_no_difference -> { SECONDARY_DB_MODEL.count } do
        model.save!
      rescue RuntimeError # do noghing.
      end
    end
  end

  test "When the save is successful, the before_commit and after_commit callbacks will be fired." do
    pri_1 = new_primary_model
    sec_1 = new_secondary_model
    sec_2 = new_secondary_model
    model = ComposeModel.new(pri_1, sec_1, sec_2)

    model.save!

    assert { model.before_commit_calls == 1 }
    assert { model.after_commit_calls == 1 }
    assert { model.after_rollback_calls == 0 }
  end

  test "When the save fails, the after_rollback callback will be fired." do
    pri = new_primary_model.tap { _1.singleton_class.after_save { raise RuntimeError } }
    sec = new_secondary_model
    model = ComposeModel.new(pri, sec)

    begin
      model.save!
    rescue RuntimeError # do noghing.
    end

    assert { model.before_commit_calls == 0 }
    assert { model.after_commit_calls == 0 }
    assert { model.after_rollback_calls == 1 }
  end

  test "dup inside a transaction does not share transaction_coordinator with the original model" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(inner_model)
        @inner_model = inner_model
        super()
        models << inner_model
      end

      attribute :after_commit_calls, :integer, default: 0
      after_commit { self.after_commit_calls += 1 }

      def replace_model(new_model)
        models.clear
        models << new_model
      end
    end

    pri_model = klass.new(new_primary_model)
    duped_after_commit_calls = nil

    ApplicationRecord.transaction do
      pri_model.save!
      duped = assert_deprecated(ActiveRecordCompose.deprecator) { pri_model.dup }
      duped.replace_model(new_secondary_model)
      duped.save!
      duped_after_commit_calls = duped.after_commit_calls
    end

    assert { pri_model.after_commit_calls == 1 }
    assert { duped_after_commit_calls == 1 }
  end

  test "saving the same model multiple times in a transaction fires commit callbacks only once" do
    pri_1 = new_primary_model
    model = ComposeModel.new(pri_1)

    ApplicationRecord.transaction do
      model.save!
      model.save!
    end

    assert { model.before_commit_calls == 1 }
    assert { model.after_commit_calls == 1 }
    assert { model.after_rollback_calls == 0 }
  end

  test "aborted save inside an outer transaction does not fire commit callbacks when outer transaction commits" do
    klass = Class.new(ComposeModel) do
      before_save { throw :abort }
    end

    model = klass.new(new_primary_model)
    result = nil

    ApplicationRecord.transaction do
      result = model.save
    end

    assert { result == false }
    assert { model.before_commit_calls == 0 }
    assert { model.after_commit_calls == 0 }
    assert { model.after_rollback_calls == 0 }
  end

  test "aborted second save inside an outer transaction preserves commit callbacks from an earlier successful save" do
    klass = Class.new(ComposeModel) do
      attribute :abort_save, :boolean, default: false
      before_save { throw :abort if abort_save }
    end

    model = klass.new(new_primary_model)

    ApplicationRecord.transaction do
      assert { model.save! }
      model.abort_save = true
      refute { model.save }
    end

    assert { model.before_commit_calls == 1 }
    assert { model.after_commit_calls == 1 }
    assert { model.after_rollback_calls == 0 }
  end

  test "partial save failure inside an outer transaction behaves consistently with ActiveRecord::Base#save" do
    # ActiveRecord::Base#save with an autosaved association aborting in before_save
    ar_account = AutosaveAccount.new(name: "foo", email: "foo@example.com")
    ar_profile = ar_account.build_profile(firstname: "Alice", lastname: "Smith", age: 20)
    ar_profile.singleton_class.before_save { throw :abort }

    ar_result = nil
    ApplicationRecord.transaction do
      ar_result = ar_account.save
    end

    refute { ar_result }
    assert { Account.exists?(ar_account.id) }
    refute { Profile.exists?(ar_profile.id) }

    # ActiveRecordCompose::Model#save follows the same transaction semantics
    pri_1 = new_primary_model
    pri_2 = new_primary_model
    pri_2.singleton_class.before_save { throw :abort }
    model = ComposeModel.new(pri_1, pri_2)

    compose_result = nil
    ApplicationRecord.transaction do
      compose_result = model.save
    end

    assert { compose_result == false }
    assert { Account.exists?(pri_1.id) }
    refute { Account.exists?(pri_2.id) }
  end

  test "raising ActiveRecord::Rollback on save failure inside transaction(requires_new: true) rolls back earlier inner models" do
    outer_account = new_primary_model
    pri_1 = new_primary_model
    pri_2 = new_primary_model
    pri_2.singleton_class.before_save { throw :abort }
    model = ComposeModel.new(pri_1, pri_2)

    ApplicationRecord.transaction do
      outer_account.save!
      ApplicationRecord.transaction(requires_new: true) do
        raise ActiveRecord::Rollback unless model.save
      end
    end

    assert { Account.exists?(outer_account.id) }
    refute { Account.exists?(pri_1.id) }
    refute { Account.exists?(pri_2.id) }
  end

  test "an empty nested compose model does not inject the default connection pool into a secondary-only parent" do
    empty_child = ComposeModel.new
    parent = ComposeModel.new(new_secondary_model, empty_child)

    assert { parent.connection_pools == [ SECONDARY_DB_MODEL.connection_pool ] }
    assert { ComposeModel.new(empty_child).connection_pools == [ ActiveRecord::Base.connection_pool ] }
  end

  test "raises ConnectionNotEstablished when no connection pool is defined for the current role" do
    model = ComposeModel.new(new_secondary_model)

    ActiveRecord::Base.connected_to(role: :reading) do
      assert_raises(ActiveRecord::ConnectionNotEstablished) { model.connection_pools }
      assert_raises(ActiveRecord::ConnectionNotEstablished) { model.save }
    end
  end

  private

  def new_primary_model = PRIMARY_DB_MODEL.new(name: "foo", email: "foo@example.com")

  def new_secondary_model = SECONDARY_DB_MODEL.new
end
