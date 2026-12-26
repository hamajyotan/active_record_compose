# frozen_string_literal: true

require "test_helper"

class ActiveRecordCompose::ActiveTransactionTest < ActiveSupport::TestCase
  test "closed? returns true and open? returns false for committed, rolledback, and invalidated states" do
    open_state = ActiveRecord::ConnectionAdapters::TransactionState.new
    open_tran = ActiveRecordCompose::TransactionSupport::ActiveTransaction.new(Struct.new(:state).new(open_state))
    refute { open_tran.closed? }
    assert { open_tran.open? }

    committed_state = ActiveRecord::ConnectionAdapters::TransactionState.new(:committed)
    committed_tran = ActiveRecordCompose::TransactionSupport::ActiveTransaction.new(Struct.new(:state).new(committed_state))
    assert { committed_tran.closed? }
    refute { committed_tran.open? }

    rolledback_state = ActiveRecord::ConnectionAdapters::TransactionState.new(:rolledback)
    rolledback_tran = ActiveRecordCompose::TransactionSupport::ActiveTransaction.new(Struct.new(:state).new(rolledback_state))
    assert { rolledback_tran.closed? }
    refute { rolledback_tran.open? }

    invalidated_state = ActiveRecord::ConnectionAdapters::TransactionState.new
    invalidated_tran = ActiveRecordCompose::TransactionSupport::ActiveTransaction.new(Struct.new(:state).new(invalidated_state))
    invalidated_state.invalidate!
    assert { invalidated_tran.closed? }
    refute { invalidated_tran.open? }
  end
end
