# frozen_string_literal: true

require "test_helper"

class CircularReferenceDetectionTest < ActiveSupport::TestCase
  class Model < ActiveRecordCompose::Model
    attribute :model
    before_validation { models << model }
  end

  test "cannot add self to models" do
    m1 = Model.new

    m1.model = m1
    assert_raises(ActiveRecordCompose::CircularReferenceDetected) do
      assert { m1.save }
    end
  end

  test "there must be no circular references from objects contained in models" do
    inner = Model.new
    middle = Model.new(model: inner)
    outer = Model.new(model: middle)

    inner.model = outer

    assert_raises(ActiveRecordCompose::CircularReferenceDetected) do
      assert { outer.save }
    end
  end

  test "if the objects in the model do not have circular references, no exceptions will occur." do
    inner = Model.new
    middle = Model.new(model: inner)
    outer = Model.new(model: middle)

    assert { outer.save }
  end

  test "raises CircularReferenceDetected instead of SystemStackError when saving with validate: false" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def add(other)
        models << other
      end
    end

    a = klass.new
    b = klass.new
    a.add(b)
    b.add(a)

    assert_raises(ActiveRecordCompose::CircularReferenceDetected) do
      a.save(validate: false)
    end
  end

  test "diamond-shaped model graph without cycle does not raise CircularReferenceDetected" do
    klass = Class.new(ActiveRecordCompose::Model) do
      def add(other)
        models << other
      end
    end

    leaf = klass.new
    left = klass.new
    right = klass.new
    root = klass.new

    left.add(leaf)
    right.add(leaf)
    root.add(left)
    root.add(right)

    assert { root.save(validate: false) }
  end
end
