# frozen_string_literal: true

require_relative '../lib/config'

module DevStudents
  class UnsafeBypassError < StandardError; end

  PROFILES = [
    {
      account_id: 'google_dev_student_a',
      display_name: 'Student A',
      email: 'student.a@local.example.test',
      family_name: 'Alpha',
      given_name: 'Student',
      id: 'student_a'
    },
    {
      account_id: 'google_dev_student_b',
      display_name: 'Student B',
      email: 'student.b@local.example.test',
      family_name: 'Alpha',
      given_name: 'Student',
      id: 'student_b'
    },
    {
      account_id: 'google_dev_student_c',
      display_name: 'Student C',
      email: 'student.c@local.example.test',
      family_name: 'Beta',
      given_name: 'Student',
      id: 'student_c'
    }
  ].freeze

  class << self
    def assert_local_bypass_safe!
      return if Config.local_mode?

      raise UnsafeBypassError, 'Dev login is disabled outside local development mode'
    end

    def all
      PROFILES
    end

    def find(student_id)
      PROFILES.find { |profile| profile[:id] == student_id.to_s }
    end
  end
end
