# frozen_string_literal: true

require "test_helper"

class ActiveRecordCompose::MultipleDatabaseCallbackTest < ActiveSupport::TestCase
  class Pri < Account
    attribute :name, :string, default: -> { "foo" }
    attribute :email, :string, default: -> { "foo@example.com" }
    attribute :tracer
    attribute :tag, :string

    before_commit { tracer << "#{tag}: before_commit" }
    after_commit { tracer << "#{tag}: after_commit" }
    after_rollback { tracer << "#{tag}: after_rollback" }
  end

  class Sec < SecondaryModel
    attribute :tracer
    attribute :tag, :string

    before_commit { tracer << "#{tag}: before_commit" }
    after_commit { tracer << "#{tag}: after_commit" }
    after_rollback { tracer << "#{tag}: after_rollback" }
  end

  class ComposeModel < ActiveRecordCompose::Model
    attribute :tracer
    attribute :tag, :string

    def initialize(*__models, tracer:, **attributes)
      __models.each { models << _1 }
      super(tracer:, **attributes)
    end

    before_commit { tracer << "#{tag}: before_commit" }
    after_commit { tracer << "#{tag}: after_commit" }
    after_rollback { tracer << "#{tag}: after_rollback" }
  end

  test "before_commit and after_commit are called upon commit" do
    tracer = []

    pri_1 = Pri.new(tracer:, tag: "---- p1")
    pri_2 = Pri.new(tracer:, tag: "---- p2")
    model = ComposeModel.new(pri_1, pri_2, tracer:, tag: "")

    assert_difference -> { Pri.count } => 2 do
      model.save!
    end
    expected =
      [
        "---- p1: before_commit",
        "---- p2: before_commit",
        ": before_commit",
        "---- p1: after_commit",
        "---- p2: after_commit",
        ": after_commit"
      ]
    assert { tracer == expected }
  end

  test "before_commit fires just before the first commit operation, and after_commit fires just after the last commit operation." do
    tracer = []

    pri_1 = Pri.new(tracer:, tag: "---- p")
    sec_1 = Sec.new(tracer:, tag: "---- s")
    model = ComposeModel.new(pri_1, sec_1, tracer:, tag: "")

    assert_difference -> { Pri.count } => 1 do
      assert_difference -> { Sec.count } => 1 do
        model.save!
      end
    end
    expected =
      [
        "---- p: before_commit",
        "---- p: after_commit",
        "---- s: before_commit",
        ": before_commit",
        "---- s: after_commit",
        ": after_commit"
      ]
    assert { tracer == expected }
  end

  test "If there are multiple database connections, after_commit will only be executed once all connections have terminated." do
    tracer = []

    pri_1 = Pri.new(tracer:, tag: "-------- p")
    inner_1 = ComposeModel.new(pri_1, tracer:, tag: "---- P")

    sec_1 = Sec.new(tracer:, tag: "-------- s")
    inner_2 = ComposeModel.new(sec_1, tracer:, tag: "---- S")

    model = ComposeModel.new(inner_1, inner_2, tracer:, tag: "")

    assert_difference -> { Pri.count } => 1 do
      assert_difference -> { Sec.count } => 1 do
        model.save!
      end
    end
    expected =
      [
        "-------- p: before_commit",
        "---- P: before_commit",
        "-------- p: after_commit",
        "---- P: after_commit",
        "-------- s: before_commit",
        "---- S: before_commit",
        ": before_commit",
        "-------- s: after_commit",
        "---- S: after_commit",
        ": after_commit"
      ]
    assert { tracer == expected }
  end

  test "When executed within an explicit transaction, the callback execution is deferred until the end of the outer transaction." do
    tracer = []

    pri_1 = Pri.new(tracer:, tag: "---- p")
    sec_1 = Sec.new(tracer:, tag: "---- s")

    model = ComposeModel.new(pri_1, sec_1, tracer:, tag: "")

    assert_difference -> { Pri.count } => 1 do
      assert_difference -> { Sec.count } => 1 do
        ApplicationRecord.transaction do
          SecondaryRecord.transaction do
            model.save!
            tracer << "inner transaction"
          end
          tracer << "secondary outer transaction"
        end
        tracer << "primary outer transaction"
      end
    end

    expected =
      [
        "inner transaction",
        "---- s: before_commit",
        "---- s: after_commit",
        "secondary outer transaction",
        "---- p: before_commit",
        ": before_commit",
        "---- p: after_commit",
        ": after_commit",
        "primary outer transaction"
      ]
    assert { tracer == expected }
  end

  test "before_commit and after_commit fire once when saved inside a savepoint transaction" do
    tracer = []
    pri_1 = Pri.new(tracer:, tag: "---- p")
    model = ComposeModel.new(pri_1, tracer:, tag: "")

    ApplicationRecord.transaction do
      ApplicationRecord.transaction(requires_new: true) do
        model.save!
      end
    end

    expected =
      [
        "---- p: before_commit",
        ": before_commit",
        "---- p: after_commit",
        ": after_commit"
      ]
    assert { tracer == expected }
  end

  test "before_commit and after_commit fire only once when saved in both a savepoint and its outer transaction" do
    tracer = []
    pri_1 = Pri.new(tracer:, tag: "---- p")
    model = ComposeModel.new(pri_1, tracer:, tag: "")

    ApplicationRecord.transaction do
      ApplicationRecord.transaction(requires_new: true) do
        model.save!
      end
      model.save!
    end

    expected =
      [
        "---- p: before_commit",
        ": before_commit",
        "---- p: after_commit",
        ": after_commit"
      ]
    assert { tracer == expected }
  end

  test "before_commit and after_commit still fire when first savepoint commits and second savepoint rolls back" do
    tracer = []
    pri_1 = Pri.new(tracer:, tag: "---- p")
    model = ComposeModel.new(pri_1, tracer:, tag: "")

    ApplicationRecord.transaction do
      ApplicationRecord.transaction(requires_new: true) do
        model.save!
      end
      ApplicationRecord.transaction(requires_new: true) do
        model.save!
        raise ActiveRecord::Rollback
      end
    end

    assert { Pri.exists?(pri_1.id) }
    assert { tracer.include?(": before_commit") }
    assert { tracer.include?(": after_commit") }
    assert { tracer.count(": before_commit") == 1 }
    assert { tracer.count(": after_commit") == 1 }
  end

  test "after_rollback fires once when two sibling savepoints commit and outer transaction rolls back" do
    tracer = []
    pri_1 = Pri.new(tracer:, tag: "---- p")
    model = ComposeModel.new(pri_1, tracer:, tag: "")

    ApplicationRecord.transaction do
      ApplicationRecord.transaction(requires_new: true) do
        model.save!
      end
      ApplicationRecord.transaction(requires_new: true) do
        model.save!
      end
      raise ActiveRecord::Rollback
    end

    refute { Pri.exists?(pri_1.id) }
    assert { tracer.count(": before_commit") == 0 }
    assert { tracer.count(": after_commit") == 0 }
    assert { tracer.count(": after_rollback") == 1 }
  end

  test "after_rollback fires consistently regardless of model order when only one DB has an outer transaction" do
    [
      ->(pri, sec) { [ pri, sec ] },
      ->(pri, sec) { [ sec, pri ] }
    ].each do |order|
      tracer = []
      pri = Pri.new(tracer:, tag: "---- p")
      sec = Sec.new(tracer:, tag: "---- s")
      failing_class = Class.new(ComposeModel) do
        after_save { raise "boom" }
      end
      model = failing_class.new(*order.call(pri, sec), tracer:, tag: "")

      assert_raises(RuntimeError) do
        ApplicationRecord.transaction do
          model.save!
        end
      end

      assert { tracer.count(": after_rollback") == 1 }
      assert { model.send(:transaction_coordinator).send(:transactions).empty? }
    end
  end

  test "before_commit and after_commit both fire on a re-entrant save inside after_commit" do
    tracer = []
    pri_1 = Pri.new(tracer:, tag: "---- p")
    sec_1 = Sec.new(tracer:, tag: "---- s")
    resaved = false

    klass = Class.new(ComposeModel) do
      after_commit do
        next if resaved

        resaved = true
        save!
      end
    end

    model = klass.new(pri_1, sec_1, tracer:, tag: "")
    model.save!

    assert { tracer.count(": before_commit") == 2 }
    assert { tracer.count(": after_commit") == 2 }
  end

  test "before_commit does not fire prematurely in multi-DB savepoint when another DB commits before outer transaction rolls back" do
    tracer = []
    pri = Pri.new(tracer:, tag: "---- p")
    sec = Sec.new(tracer:, tag: "---- s")
    model = ComposeModel.new(pri, sec, tracer:, tag: "")

    ApplicationRecord.transaction do
      SecondaryRecord.transaction do
        ApplicationRecord.transaction(requires_new: true) do
          model.save!
        end
      end
      refute { tracer.include?(": before_commit") }
      refute { tracer.include?(": after_commit") }
      raise ActiveRecord::Rollback
    end

    assert { tracer.count(": before_commit") == 0 }
    assert { tracer.count(": after_commit") == 0 }
    assert { tracer.count(": after_rollback") == 1 }
    assert { model.send(:transaction_coordinator).send(:transactions).empty? }
  end

  test "before_commit and after_commit fire on the final outer transaction in multi-DB savepoint" do
    tracer = []
    pri = Pri.new(tracer:, tag: "---- p")
    sec = Sec.new(tracer:, tag: "---- s")
    model = ComposeModel.new(pri, sec, tracer:, tag: "")

    ApplicationRecord.transaction do
      SecondaryRecord.transaction do
        ApplicationRecord.transaction(requires_new: true) do
          model.save!
        end
      end
      tracer << "secondary outer committed"
      refute { tracer.include?(": before_commit") }
      refute { tracer.include?(": after_commit") }
    end

    expected = [
      "---- s: before_commit",
      "---- s: after_commit",
      "secondary outer committed",
      "---- p: before_commit",
      ": before_commit",
      "---- p: after_commit",
      ": after_commit"
    ]
    assert { tracer == expected }
  end

  test "before_commit and after_commit fire once when two sibling savepoints both commit" do
    tracer = []
    pri = Pri.new(tracer:, tag: "---- p")
    model = ComposeModel.new(pri, tracer:, tag: "")

    ApplicationRecord.transaction do
      ApplicationRecord.transaction(requires_new: true) do
        model.save!
      end
      ApplicationRecord.transaction(requires_new: true) do
        model.save!
      end
    end

    assert { tracer.count(": before_commit") == 1 }
    assert { tracer.count(": after_commit") == 1 }
  end

  test "after_rollback fires and commit callbacks are suppressed when one DB rolls back and another commits" do
    [
      [ ApplicationRecord, SecondaryRecord ],
      [ SecondaryRecord, ApplicationRecord ]
    ].each do |outer_db, inner_db|
      tracer = []
      pri = Pri.new(tracer:, tag: "---- p")
      sec = Sec.new(tracer:, tag: "---- s")
      model = ComposeModel.new(pri, sec, tracer:, tag: "")

      outer_db.transaction do
        inner_db.transaction do
          model.save!
          raise ActiveRecord::Rollback
        end
      end

      assert { tracer.count(": before_commit") == 0 }
      assert { tracer.count(": after_commit") == 0 }
      assert { tracer.count(": after_rollback") == 1 }
      assert { model.send(:transaction_coordinator).send(:transactions).empty? }
      assert { model.send(:transaction_coordinator).send(:groups).empty? }
    end
  end

  test "after_rollback fires when save fails mid-persistence with only one DB having an outer transaction" do
    aborting_sec_class = Class.new(Sec) do
      before_save { throw :abort }
    end

    tracer = []
    pri = Pri.new(tracer:, tag: "---- p")
    sec = aborting_sec_class.new(tracer:, tag: "---- s")
    model = ComposeModel.new(pri, sec, tracer:, tag: "")

    result = nil
    SecondaryRecord.transaction do
      result = model.save
    end

    refute { result }
    refute { Pri.exists?(pri.id) }
    assert { tracer.count(": before_commit") == 0 }
    assert { tracer.count(": after_commit") == 0 }
    assert { tracer.count(": after_rollback") == 1 }
  end

  test "before_commit and after_commit still fire when an earlier multi-DB save succeeds and a later save partially rolls back" do
    tracer = []
    pri = Pri.new(tracer:, tag: "---- p")
    sec = Sec.new(tracer:, tag: "---- s")
    model = ComposeModel.new(pri, sec, tracer:, tag: "")

    ApplicationRecord.transaction do
      model.save!

      SecondaryRecord.transaction do
        model.save!
        raise ActiveRecord::Rollback
      end
    end

    assert { Pri.exists?(pri.id) }
    assert { Sec.exists?(sec.id) }
    assert { tracer.count(": before_commit") == 1 }
    assert { tracer.count(": after_commit") == 1 }
    assert { tracer.count(": after_rollback") == 0 }
  end

  test "before_commit and after_commit fire on a re-entrant save inside after_rollback" do
    tracer = []
    pri = Pri.new(tracer:, tag: "---- p")
    retried = false
    allow_commit = false

    klass = Class.new(ComposeModel) do
      after_save { raise ActiveRecord::Rollback unless allow_commit }
      after_rollback do
        next if retried

        retried = true
        allow_commit = true
        save!
      end
    end

    model = klass.new(pri, tracer:, tag: "")
    refute { model.save }

    assert { Pri.exists?(pri.id) }
    assert { tracer.count(": after_rollback") == 1 }
    assert { tracer.count(": before_commit") == 1 }
    assert { tracer.count(": after_commit") == 1 }
    assert { tracer.index(": before_commit") < tracer.index(": after_commit") }
  end

  test "before_commit and after_commit still fire when a re-entrant savepoint inside after_save rolls back" do
    tracer = []
    pri = Pri.new(tracer:, tag: "---- p")
    reentered = false

    klass = Class.new(ComposeModel) do
      after_save do
        next if reentered

        reentered = true
        ApplicationRecord.transaction(requires_new: true) do
          save!
          raise ActiveRecord::Rollback
        end
      end
    end

    model = klass.new(pri, tracer:, tag: "")
    assert { model.save! }

    assert { Pri.exists?(pri.id) }
    assert { tracer.count(": before_commit") == 1 }
    assert { tracer.count(": after_commit") == 1 }
    assert { tracer.count(": after_rollback") == 0 }
  end

  test "before_commit and after_commit still fire when a re-entrant savepoint inside before_save rolls back" do
    tracer = []
    pri = Pri.new(tracer:, tag: "---- p")
    reentered = false

    klass = Class.new(ComposeModel) do
      before_save do
        next if reentered

        reentered = true
        ApplicationRecord.transaction(requires_new: true) do
          save!
          raise ActiveRecord::Rollback
        end
      end
    end

    model = klass.new(pri, tracer:, tag: "")
    assert { model.save! }

    assert { Pri.exists?(pri.id) }
    assert { tracer.count(": before_commit") == 1 }
    assert { tracer.count(": after_commit") == 1 }
    assert { tracer.count(": after_rollback") == 0 }
  end

  test "after_rollback fires when update! adds a secondary DB model during assign_attributes and that DB rolls back" do
    tracer = []
    pri = Pri.new(tracer:, tag: "---- p")
    sec = Sec.new(tracer:, tag: "---- s")

    klass = Class.new(ComposeModel) do
      define_method(:attach_secondary=) do |flag|
        models << sec if flag
      end
    end

    model = klass.new(pri, tracer:, tag: "")

    ApplicationRecord.transaction do
      SecondaryRecord.transaction do
        model.update!(attach_secondary: true)
        raise ActiveRecord::Rollback
      end
    end

    assert { tracer.count(": before_commit") == 0 }
    assert { tracer.count(": after_commit") == 0 }
    assert { tracer.count(": after_rollback") == 1 }
  end

  test "after_rollback fires when update! switches from empty models to a secondary DB model and the outer primary transaction rolls back" do
    tracer = []
    sec = Sec.new(tracer:, tag: "---- s")

    klass = Class.new(ComposeModel) do
      define_method(:attach_secondary=) do |flag|
        models << sec if flag
      end
    end

    model = klass.new(tracer:, tag: "")

    ApplicationRecord.transaction do
      model.update!(attach_secondary: true)
      raise ActiveRecord::Rollback
    end

    assert { tracer.count(": before_commit") == 0 }
    assert { tracer.count(": after_commit") == 0 }
    assert { tracer.count(": after_rollback") == 1 }
  end

  test "after_rollback fires when update! switches from empty models to a secondary DB model and before_commit raises" do
    tracer = []
    sec = Sec.new(tracer:, tag: "---- s")

    klass = Class.new(ComposeModel) do
      define_method(:attach_secondary=) do |flag|
        models << sec if flag
      end

      before_commit { raise "boom" }
    end

    model = klass.new(tracer:, tag: "")

    error = assert_raises(RuntimeError) { model.update!(attach_secondary: true) }
    assert { error.message == "boom" }
    assert { tracer.count(": before_commit") == 1 }
    assert { tracer.count(": after_commit") == 0 }
    assert { tracer.count(": after_rollback") == 1 }
  end

  test "after_rollback fires when update! replaces a primary DB model with a secondary DB model and the outer primary transaction rolls back" do
    tracer = []
    pri = Pri.new(tracer:, tag: "---- p")
    sec = Sec.new(tracer:, tag: "---- s")

    klass = Class.new(ComposeModel) do
      define_method(:switch_to_secondary=) do |flag|
        if flag
          models.clear
          models << sec
        end
      end
    end

    model = klass.new(pri, tracer:, tag: "")

    ApplicationRecord.transaction do
      model.update!(switch_to_secondary: true)
      raise ActiveRecord::Rollback
    end

    assert { tracer.count(": before_commit") == 0 }
    assert { tracer.count(": after_commit") == 0 }
    assert { tracer.count(": after_rollback") == 1 }
  end

  test "transaction callbacks keep firing on subsequent saves after an inner AR after_commit raises" do
    failing_pri_class = Class.new(Pri) do
      self.table_name = "accounts"
      attr_accessor :should_fail

      after_commit { raise "boom" if should_fail }
    end

    tracer = []
    pri = failing_pri_class.new(tracer:, tag: "---- p")
    pri.should_fail = true
    model = ComposeModel.new(pri, tracer:, tag: "")

    error = assert_raises(RuntimeError) { model.save! }
    assert { error.message == "boom" }

    tracer.clear
    pri.should_fail = false
    pri.name = "updated"
    model.save!

    assert { tracer.count(": before_commit") == 1 }
    assert { tracer.count(": after_commit") == 1 }
    assert { tracer.count(": after_rollback") == 0 }

    tracer.clear
    ApplicationRecord.transaction do
      pri.name = "rolled back"
      model.save!
      raise ActiveRecord::Rollback
    end

    assert { tracer.count(": before_commit") == 0 }
    assert { tracer.count(": after_commit") == 0 }
    assert { tracer.count(": after_rollback") == 1 }
  end

  test "transaction callbacks keep firing after an inner AR after_rollback raises" do
    failing_pri_class = Class.new(Pri) do
      self.table_name = "accounts"
      attr_accessor :should_fail

      after_rollback { raise "rollback boom" if should_fail }
    end

    tracer = []
    pri = failing_pri_class.new(tracer:, tag: "---- p")
    pri.should_fail = true
    model = ComposeModel.new(pri, tracer:, tag: "")

    error = assert_raises(RuntimeError) do
      ApplicationRecord.transaction do
        model.save!
        raise ActiveRecord::Rollback
      end
    end
    assert { error.message == "rollback boom" }

    tracer.clear
    pri.should_fail = false
    model.save!

    assert { tracer.count(": before_commit") == 1 }
    assert { tracer.count(": after_commit") == 1 }
    assert { tracer.count(": after_rollback") == 0 }
  end

  test "transaction callbacks keep firing on parent after a nested child compose after_commit raises" do
    failing_child_class = Class.new(ComposeModel) do
      attr_accessor :should_fail

      after_commit { raise "child boom" if should_fail }
    end

    tracer = []
    pri = Pri.new(tracer:, tag: "-------- p")
    child = failing_child_class.new(pri, tracer:, tag: "---- c")
    child.should_fail = true
    parent = ComposeModel.new(child, tracer:, tag: "")

    error = assert_raises(RuntimeError) { parent.save! }
    assert { error.message == "child boom" }

    tracer.clear
    child.should_fail = false
    pri.name = "updated"
    parent.save!

    assert { tracer.count(": before_commit") == 1 }
    assert { tracer.count(": after_commit") == 1 }
  end

  test "transaction callbacks keep firing after a committed savepoint whose outer transaction fails in after_commit" do
    failing_pri_class = Class.new(Pri) do
      self.table_name = "accounts"
      attr_accessor :should_fail

      after_commit { raise "outer boom" if should_fail }
    end

    tracer = []
    pri = failing_pri_class.new(tracer:, tag: "---- p")
    pri.should_fail = true
    model = ComposeModel.new(pri, tracer:, tag: "")

    assert_raises(RuntimeError) do
      ApplicationRecord.transaction do
        ApplicationRecord.transaction(requires_new: true) do
          model.save!
        end
      end
    end

    tracer.clear
    pri.should_fail = false
    pri.name = "next"
    ApplicationRecord.transaction do
      model.save!
    end

    assert { tracer.count(": before_commit") == 1 }
    assert { tracer.count(": after_commit") == 1 }
  end

  test "after_rollback fires in multi-DB save when an inner DB after_commit raises and the outer DB rolls back" do
    failing_pri_class = Class.new(Pri) do
      self.table_name = "accounts"
      attr_accessor :should_fail

      after_commit { raise "pri boom" if should_fail }
    end

    tracer = []
    pri = failing_pri_class.new(tracer:, tag: "---- p")
    pri.should_fail = true
    sec = Sec.new(tracer:, tag: "---- s")
    model = ComposeModel.new(pri, sec, tracer:, tag: "")

    error = assert_raises(RuntimeError) { model.save! }
    assert { error.message == "pri boom" }

    assert { Pri.exists?(pri.id) }
    refute { Sec.exists?(sec.id) }
    assert { tracer.count(": after_rollback") == 1 }
    assert { model.send(:transaction_coordinator).send(:transactions).empty? }

    tracer.clear
    pri.should_fail = false
    pri.name = "recovered"
    model.save!

    assert { tracer.count(": before_commit") == 1 }
    assert { tracer.count(": after_commit") == 1 }
  end

  test "transaction callbacks keep firing after a tracked transaction is invalidated" do
    tracer = []
    pri = Pri.new(tracer:, tag: "---- p")
    model = ComposeModel.new(pri, tracer:, tag: "")

    state = ActiveRecord::ConnectionAdapters::TransactionState.new
    coordinator = model.send(:transaction_coordinator)
    coordinator.add_transaction(Object.new, 1, state:, callback_owner_state: state)
    coordinator.on_before_comitted { }
    state.invalidate!

    model.save!

    assert { tracer.count(": before_commit") == 1 }
    assert { tracer.count(": after_commit") == 1 }
    assert { tracer.count(": after_rollback") == 0 }
  end

  test "nested requires_new joinable: false transaction inside joinable: true does not fire commit callbacks when outer rolls back" do
    tracer = []
    pri = Pri.new(tracer:, tag: "---- p")
    model = ComposeModel.new(pri, tracer:, tag: "")

    ApplicationRecord.transaction do
      model.save!
      ApplicationRecord.transaction(requires_new: true, joinable: false) do
        pri.name = "updated"
        model.save!
      end
      refute { tracer.include?(": before_commit") }
      refute { tracer.include?(": after_commit") }
      raise ActiveRecord::Rollback
    end

    refute { Pri.exists?(pri.id) }
    assert { tracer.count(": before_commit") == 0 }
    assert { tracer.count(": after_commit") == 0 }
    assert { tracer.count(": after_rollback") == 1 }
  end

  test "nested requires_new joinable: false transaction inside joinable: true fires commit callbacks once when outer commits" do
    tracer = []
    pri = Pri.new(tracer:, tag: "---- p")
    model = ComposeModel.new(pri, tracer:, tag: "")

    ApplicationRecord.transaction do
      model.save!
      ApplicationRecord.transaction(requires_new: true, joinable: false) do
        pri.name = "updated"
        model.save!
      end
      refute { tracer.include?(": before_commit") }
      refute { tracer.include?(": after_commit") }
    end

    assert { Pri.exists?(pri.id) }
    assert { tracer.count(": before_commit") == 1 }
    assert { tracer.count(": after_commit") == 1 }
    assert { tracer.count(": after_rollback") == 0 }
  end

  test "outer commit callbacks still fire when nested requires_new joinable: false transaction rolls back" do
    tracer = []
    pri = Pri.new(tracer:, tag: "---- p")
    model = ComposeModel.new(pri, tracer:, tag: "")

    ApplicationRecord.transaction do
      model.save!
      ApplicationRecord.transaction(requires_new: true, joinable: false) do
        pri.name = "rolled_back"
        model.save!
        raise ActiveRecord::Rollback
      end
    end

    assert { Pri.exists?(pri.id) }
    assert { pri.reload.name == "foo" }
    assert { tracer.count(": before_commit") == 1 }
    assert { tracer.count(": after_commit") == 1 }
    assert { tracer.count(": after_rollback") == 0 }
  end

  test "commit callbacks do not fire when save fails inside a committed outer transaction" do
    aborting_pri_class = Class.new(Pri) do
      self.table_name = "accounts"
      before_save { throw :abort }
    end

    tracer = []
    pri = aborting_pri_class.new(tracer:, tag: "---- p")
    model = ComposeModel.new(pri, tracer:, tag: "")

    result = nil
    ApplicationRecord.transaction do
      result = model.save
    end

    refute { result }
    assert { tracer.count(": before_commit") == 0 }
    assert { tracer.count(": after_commit") == 0 }
    assert { tracer.count(": after_rollback") == 0 }
  end

  test "commit callbacks do not fire when save! raises and is rescued inside a committed outer transaction" do
    aborting_pri_class = Class.new(Pri) do
      self.table_name = "accounts"
      before_save { throw :abort }
    end

    tracer = []
    pri = aborting_pri_class.new(tracer:, tag: "---- p")
    model = ComposeModel.new(pri, tracer:, tag: "")

    ApplicationRecord.transaction do
      assert_raises(ActiveRecord::RecordNotSaved) { model.save! }
    end

    assert { tracer.count(": before_commit") == 0 }
    assert { tracer.count(": after_commit") == 0 }
    assert { tracer.count(": after_rollback") == 0 }
  end

  test "commit callbacks still fire when an earlier save succeeded and a later save fails inside a committed outer transaction" do
    aborting_pri_class = Class.new(Pri) do
      self.table_name = "accounts"
      attr_accessor :should_abort

      before_save { throw :abort if should_abort }
    end

    tracer = []
    pri = aborting_pri_class.new(tracer:, tag: "---- p")
    model = ComposeModel.new(pri, tracer:, tag: "")

    ApplicationRecord.transaction do
      assert { model.save }
      pri.should_abort = true
      pri.name = "failed"
      refute { model.save }
    end

    assert { tracer.count(": before_commit") == 1 }
    assert { tracer.count(": after_commit") == 1 }
    assert { tracer.count(": after_rollback") == 0 }
  end

  test "after_rollback fires when save fails inside a rolled-back outer transaction" do
    aborting_pri_class = Class.new(Pri) do
      self.table_name = "accounts"
      before_save { throw :abort }
    end

    tracer = []
    pri = aborting_pri_class.new(tracer:, tag: "---- p")
    model = ComposeModel.new(pri, tracer:, tag: "")

    ApplicationRecord.transaction do
      refute { model.save }
      raise ActiveRecord::Rollback
    end

    assert { tracer.count(": before_commit") == 0 }
    assert { tracer.count(": after_commit") == 0 }
    assert { tracer.count(": after_rollback") == 1 }
  end
end
