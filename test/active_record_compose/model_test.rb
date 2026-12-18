# frozen_string_literal: true

require "test_helper"

class ActiveRecordCompose::ModelTest < ActiveSupport::TestCase
  class ComposedModel < ActiveRecordCompose::Model
    def initialize(account = Account.new)
      @account = account
      @profile = account.then { _1.profile || _1.build_profile }
      super()
      models << account << profile
    end

    delegate_attribute :name, :email, to: :account
    delegate_attribute :firstname, :lastname, :age, to: :profile

    private

    attr_reader :account, :profile
  end

  test "when invalid, an error object is set" do
    model = ComposedModel.new
    model.assign_attributes(invalid_attributes)

    assert { model.invalid? }
    assert { model.errors.of_kind?(:name, :blank) }
    assert { model.errors.of_kind?(:firstname, :too_long) }
    assert { model.errors.of_kind?(:lastname, :too_long) }
    assert { model.errors.of_kind?(:age, :greater_than_or_equal_to) }
    expected_error_messasges =
      [
        "Name can't be blank",
        "Email can't be blank",
        "Firstname is too long (maximum is 32 characters)",
        "Lastname is too long (maximum is 32 characters)",
        "Age must be greater than or equal to 0"
      ]
    assert { model.errors.to_a.sort == expected_error_messasges.sort }
  end

  test "when invalid, models are not saved." do
    model = ComposedModel.new
    model.assign_attributes(invalid_attributes)

    assert { model.save == false }
    e = assert_raises(ActiveRecord::RecordInvalid) { model.save! }
    assert { model == e.record }
  end

  test "when valid assign, #save is performed for each model entered in models by save." do
    model = ComposedModel.new
    model.assign_attributes(valid_attributes)

    assert { model.valid? == true }
    assert_difference -> { Account.count } => 1, -> { Profile.count } => 1 do
      model.save!
    end
  end

  test "pushed nil object must be ignored." do
    model_class = Class.new(ComposedModel) do
      def push_falsy_object_to_models = models << nil
    end
    model = model_class.new
    model.assign_attributes(valid_attributes)
    model.push_falsy_object_to_models

    assert { model.valid? == true }
    assert { model.save == true }
  end

  test "errors made during internal model storage are propagated externally." do
    account_with_bang = Class.new(Account) do
      after_save { raise "bang!" }
    end

    model = ComposedModel.new(account_with_bang.new)
    model.assign_attributes(valid_attributes)

    e = assert_raises(RuntimeError) { model.save }
    assert { e.message == "bang!" }
    e = assert_raises(RuntimeError) { model.save! }
    assert { e.message == "bang!" }
  end

  test "RecordInvalid errors that occur during internal saving of the model are propagated externally only if #save!" do
    model_class = Class.new(ComposedModel) do
      after_save { Account.create!(name: nil, email: nil) }
    end
    model = model_class.new
    model.assign_attributes(valid_attributes)

    assert { model.save == false }
    assert_raises(ActiveRecord::RecordInvalid) do
      model.save!
    end
  end

  test "attributes defined by .delegate_attributes should be included" do
    model_class = Class.new(ComposedModel) do
      attribute :foo
    end
    model = model_class.new
    model.assign_attributes(valid_attributes)
    model.foo = "foobar"

    assert { model.attributes == { "foo" => "foobar", **valid_attributes.stringify_keys } }
  end

  test "calling #dup emits a deprecation warning" do
    model = ComposedModel.new

    duped = assert_deprecated(/#dup.*1\.5\.0/, ActiveRecordCompose.deprecator) do
      model.dup
    end

    assert { duped.is_a?(ComposedModel) }
    refute { duped.equal?(model) }
  end

  test "calling #clone emits a deprecation warning" do
    model = ComposedModel.new
    model.freeze

    cloned = assert_deprecated(/#clone.*1\.5\.0/, ActiveRecordCompose.deprecator) do
      model.clone(freeze: false)
    end

    assert { cloned.is_a?(ComposedModel) }
    refute { cloned.equal?(model) }
    refute { cloned.frozen? }
  end

  test "#update rolls back database side-effects from assign_attributes when validation fails" do
    account = Account.create!(name: "Alice", email: "alice@example.com")
    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(account)
        @account = account
        super()
        models << account
      end

      attribute :after_rollback_called, :boolean, default: false

      delegate_attribute :name, :profile, to: :account
      after_rollback { self.after_rollback_called = true }

      private attr_reader :account
    end

    model = klass.new(account)
    new_profile = Profile.new(firstname: "New", lastname: "Name", age: 25)

    assert_no_changes -> { Profile.count } do
      refute { model.update(profile: new_profile, name: "") }
    end
    refute { model.after_rollback_called }
  end

  test "#update! rolls back database side-effects from assign_attributes when validation fails" do
    account = Account.create!(name: "Alice", email: "alice@example.com")
    klass = Class.new(ActiveRecordCompose::Model) do
      def self.name = "UpdateBangTestModel"

      def initialize(account)
        @account = account
        super()
        models << account
      end

      attribute :after_rollback_called, :boolean, default: false

      delegate_attribute :name, :profile, to: :account
      after_rollback { self.after_rollback_called = true }

      private attr_reader :account
    end

    model = klass.new(account)
    new_profile = Profile.new(firstname: "New", lastname: "Name", age: 25)

    assert_no_changes -> { Profile.count } do
      assert_raises(ActiveRecord::RecordInvalid) do
        model.update!(profile: new_profile, name: "")
      end
    end
    refute { model.after_rollback_called }
  end

  if ActiveModel.version >= Gem::Version.new("8.0")
    test "calling #valid?, #invalid?, and #validate on a frozen model works" do
      valid_model = ComposedModel.new.tap { _1.assign_attributes(valid_attributes) }.freeze
      assert { valid_model.valid? }
      refute { valid_model.invalid? }
      assert { valid_model.validate }
      refute { valid_model.valid?(:education) }

      invalid_model = ComposedModel.new.tap { _1.assign_attributes(invalid_attributes) }.freeze
      refute { invalid_model.valid? }
      assert { invalid_model.invalid? }
      refute { invalid_model.validate }
      assert { invalid_model.errors.present? }

      plain_class = Class.new(ActiveRecordCompose::Model) do
        attribute :name, :string
        validates :name, presence: true
      end
      plain_valid = plain_class.new(name: "Alice").freeze
      assert { plain_valid.valid? }
      plain_invalid = plain_class.new(name: "").freeze
      refute { plain_invalid.valid? }
    end
  end

  test "model is invalid and does not save when an inner model aborts in before_validation without adding errors" do
    should_abort = true
    aborting_account_class = Class.new(Account) do
      self.table_name = "accounts"
      before_validation { throw :abort if should_abort }
    end

    klass = Class.new(ActiveRecordCompose::Model) do
      def self.name = "AbortingInnerValidationModel"

      def initialize(account)
        super()
        models << account
      end
    end

    account = aborting_account_class.new(name: "Alice", email: "alice@example.com")
    model = klass.new(account)

    refute { model.valid? }
    assert { model.invalid? }
    assert { model.errors.empty? }
    assert_no_changes -> { Account.count } do
      refute { model.save }
      assert_raises(ActiveRecord::RecordInvalid) { model.save! }
    end

    should_abort = false
    assert { model.valid? }
    assert_difference -> { Account.count } => 1 do
      assert { model.save! }
    end
  end

  test "invalid state from an inner model aborting in before_validation propagates through nested compose models" do
    aborting_account_class = Class.new(Account) do
      self.table_name = "accounts"
      before_validation { throw :abort }
    end

    inner_class = Class.new(ActiveRecordCompose::Model) do
      def initialize(account)
        super()
        models << account
      end
    end

    outer_class = Class.new(ActiveRecordCompose::Model) do
      def initialize(inner)
        super()
        models << inner
      end
    end

    account = aborting_account_class.new(name: "Alice", email: "alice@example.com")
    outer = outer_class.new(inner_class.new(account))

    refute { outer.valid? }
    assert_no_changes -> { Account.count } do
      refute { outer.save }
    end
  end

  test "inner model aborting in before_validation is ignored when registered with destroy: true" do
    aborting_account_class = Class.new(Account) do
      self.table_name = "accounts"
      before_validation { throw :abort }
    end

    klass = Class.new(ActiveRecordCompose::Model) do
      def initialize(account)
        super()
        models.push(account, destroy: true)
      end
    end

    account = aborting_account_class.new(name: "Alice", email: "alice@example.com")
    model = klass.new(account)

    assert { model.valid? }
  end

  test "model is invalid and does not save when errors are added in after_validation" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def self.name = "AfterValidationErrorModel"

      def initialize(account)
        super()
        models << account
      end

      after_validation { errors.add(:base, "invalid in after_validation") }
    end

    account = Account.new(name: "Alice", email: "alice@example.com")
    model = klass.new(account)

    refute { model.valid? }
    assert { model.invalid? }
    assert { model.errors.to_a == [ "invalid in after_validation" ] }
    assert_no_changes -> { Account.count } do
      refute { model.save }
      assert_raises(ActiveRecord::RecordInvalid) { model.save! }
    end
  end

  test "errors added in after_validation of a nested compose model propagate to the parent" do
    inner_class = Class.new(ActiveRecordCompose::Model) do
      def initialize(account)
        super()
        models << account
      end

      after_validation { errors.add(:base, "child after_validation error") }
    end

    outer_class = Class.new(ActiveRecordCompose::Model) do
      def initialize(inner)
        super()
        models << inner
      end
    end

    account = Account.new(name: "Alice", email: "alice@example.com")
    outer = outer_class.new(inner_class.new(account))

    refute { outer.valid? }
    assert { outer.errors.to_a == [ "child after_validation error" ] }
    assert_no_changes -> { Account.count } do
      refute { outer.save }
    end
  end

  test "clearing errors in after_validation does not turn an invalid validation result into valid" do
    klass = Class.new(ActiveRecordCompose::Model) do
      attribute :name, :string
      validates :name, presence: true
      after_validation { errors.clear }
    end

    model = klass.new(name: "")

    refute { model.valid? }
    assert { model.invalid? }
  end

  private

  def valid_attributes
    {
      name: "foo",
      email: "foo@example.com",
      firstname: "bar",
      lastname: "baz",
      age: 45
    }
  end

  def invalid_attributes
    {
      name: nil,
      email: nil,
      firstname: "*" * 33,
      lastname: "*" * 33,
      age: -1
    }
  end
end
