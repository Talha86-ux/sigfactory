# frozen_string_literal: true

require "minitest/autorun"
require_relative "together"

class TogetherTest < Minitest::Test
  def test_answers_in_the_order_of_the_jobs
    jobs = (1..9).map { |n| -> { sleep(0.01 * (10 - n)) && n * n } }
    assert_equal (1..9).map { _1 * _1 }, Pipeline::Together.run(jobs)
  end

  def test_the_first_job_in_order_that_raised_raises
    jobs = [-> { 1 }, -> { sleep 0.05; raise ArgumentError, "second" }, -> { raise KeyError, "third" }]
    error = assert_raises(ArgumentError) { Pipeline::Together.run(jobs) }
    assert_equal "second", error.message
  end

  def test_no_jobs
    assert_equal [], Pipeline::Together.run([])
  end
end
