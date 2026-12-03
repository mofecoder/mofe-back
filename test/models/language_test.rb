# frozen_string_literal: true

require 'test_helper'

class LanguageTest < ActiveSupport::TestCase
  ACL_LINK = '<a href="https://github.com/atcoder/ac-library/releases/tag/v1.5.1" target="_blank">' \
             'AtCoder Library v1.5.1</a>'

  def build(mode)
    Language.build(Rails.application.config.x.languages, mode)
  end

  test "config/languages.json is loaded" do
    assert_operator Language.all.size, :>, 0
    assert Language.all.frozen?
    Language::MODES.each do |mode|
      with_judge_languages(mode) do
        keys = Language.all.map { |l| l['key'] }
        assert_equal keys.uniq, keys, mode
        assert Language.all.all?(&:frozen?), mode
      end
    end
  end

  test "the default mode is old" do
    assert_equal 'old', Language.mode
    assert_equal 'old', Language.parse_mode(nil)
    assert_equal 'old', Language.parse_mode('')
    assert_equal 'both', Language.parse_mode('both')
    assert_raises(ArgumentError) { Language.parse_mode('BOTH') }
    assert_raises(ArgumentError) { Language.parse_mode('legacy') }
  end

  test "every configured language belongs to exactly one group" do
    config = Rails.application.config.x
    language_keys = config.languages.map { |language| language.fetch('key') }
    grouped_keys = config.language_groups.values.flat_map { |group| group.fetch('languages') }

    assert_equal language_keys.tally, grouped_keys.tally
  end

  test "Python group includes both interpreters and their aliases in every mode" do
    assert_includes Language.groups, { key: 'python', name: 'Python' }
    assert_equal({ key: 'python', name: 'Python' }, Language.group_of('pypy3'))

    Language::MODES.each do |mode|
      with_judge_languages(mode) do
        langs = Language.langs_for_groups(['python'])
        assert_empty %w[python pypy3 python:3.12.4 pypy310:7.3.16 python36] - langs, mode
        assert_not_includes langs, 'cpp23', mode
      end
    end
  end

  test "all languages have group metadata in every mode" do
    groups = Language.groups.map { |group| group.values_at(:key, :name) }.to_set
    Language::MODES.each do |mode|
      with_judge_languages(mode) do
        assert Language.all.all? { |language| groups.include?(language.values_at('group', 'group_name')) }, mode
      end
    end
  end

  test "all follows the mode" do
    assert_equal 'C++23 (g++ 12.2.0)', Language.all.find { |l| l['key'] == 'cpp23_gcc:12.2.0' }['name']
    with_judge_languages('both') do
      assert_equal '【旧】C++23 (g++ 12.2.0)', Language.all.find { |l| l['key'] == 'cpp23_gcc:12.2.0' }['name']
    end
    with_judge_languages('new') do
      assert_nil Language.all.find { |l| l['key'] == 'cpp23_gcc:12.2.0' }
    end
  end

  test "old offers only the languages of the legacy judge" do
    all = build('old')
    active = all.select { |l| l['active'] }
    assert_equal 19, active.size
    assert active.all? { |l| l['legacy'] }

    cpp = all.find { |l| l['key'] == 'cpp23_gcc:12.2.0' }
    assert_equal({
      'key' => 'cpp23_gcc:12.2.0', 'name' => 'C++23 (g++ 12.2.0)', 'mime' => 'text/x-c++src',
      'active' => true, 'legacy' => true, 'libraries' => ACL_LINK, 'aliases' => [],
      'compile_command' => 'g++-12 ./Main.cpp -O2 -lm -std=gnu++2b -I/opt/ac-library -I/opt/testlib -o Main.out -DONLINE_JUDGE -Wall -Wextra',
      'run_command' => './Main.out',
      'group' => 'cpp', 'group_name' => 'C++',
    }, cpp)

    # 旧ジャッジの Text はコンパイルしない
    text = all.find { |l| l['key'] == 'text_cat:9.1' }
    assert_equal [nil, 'cat Main.txt', ''], text.values_at('compile_command', 'run_command', 'libraries')

    # 新しい言語は提出できないが、名前は引ける
    current = all.find { |l| l['key'] == 'cpp23' }
    assert_equal [false, false], [current['active'], current['legacy']]
  end

  test "both offers new languages first and then the legacy judge with a prefix" do
    all = build('both')
    active = all.select { |l| l['active'] }
    languages = Rails.application.config.x.languages
    new_count = languages.count { |l| l['active'] }
    legacy_count = languages.select { |l| l['active'] }.sum { |l| l['aliases'].size }
    assert_equal new_count + legacy_count, active.size
    assert_equal [false] * new_count + [true] * legacy_count, active.map { |l| l['legacy'] }
    assert active.select { |l| l['legacy'] }.all? { |l| l['name'].start_with?('【旧】') }
    assert_equal languages.first['name'], active.first['name']
    # 旧言語（active でない）は旧ジャッジでもジャッジできないので、旧ジャッジの項目にしない
    assert_equal false, all.find { |l| l['key'] == 'cpp17_gcc10' }['active']
    assert_equal false, all.find { |l| l['key'] == 'cpp17_gcc10' }['legacy']
    # 新しい言語の項目に legacy とグループの情報を付ける
    cpp = all.find { |l| l['key'] == 'cpp23' }
    original = languages.find { |l| l['key'] == 'cpp23' }
    assert_equal original.merge('legacy' => false, 'group' => 'cpp', 'group_name' => 'C++'), cpp
  end

  test "new has no items of the legacy judge" do
    all = build('new')
    assert_equal Rails.application.config.x.languages.size, all.size
    assert all.none? { |l| l['legacy'] }
    assert_equal Rails.application.config.x.languages.count { |l| l['active'] }, all.count { |l| l['active'] }
  end

  test "find_by_lang finds a language by key or alias" do
    with_judge_languages('new') do
      assert_equal 'cpp23', Language.find_by_lang('cpp23')['key']
      assert_equal 'cpp23', Language.find_by_lang('cpp23_gcc:12.2.0')['key']
    end
    with_judge_languages('both') do
      # 並行運用のあいだは、過去の提出も旧ジャッジの項目として表示される
      assert_equal '【旧】C++23 (g++ 12.2.0)', Language.find_by_lang('cpp23_gcc:12.2.0')['name']
    end
    assert_equal 'python:3.11.4', Language.find_by_lang('python:3.11.4')['key']
    assert_nil Language.find_by_lang('cpp')
    assert_nil Language.find_by_lang(nil)
  end

  test "submittable? accepts only the key of an active item" do
    # old（デフォルト）: 旧ジャッジの言語だけ
    assert Language.submittable?('cpp23_gcc:12.2.0')
    assert Language.submittable?('dc:1.4.1')
    assert_not Language.submittable?('cpp23')
    assert_not Language.submittable?('python:3.11.4')

    with_judge_languages('both') do
      assert Language.submittable?('cpp23')
      assert Language.submittable?('cpp23_gcc:12.2.0')
      assert_not Language.submittable?('cpp17_gcc10')
    end

    with_judge_languages('new') do
      assert Language.submittable?('cpp23')
      assert Language.submittable?('dc')
      assert_not Language.submittable?('cpp23_gcc:12.2.0')
      assert_not Language.submittable?('python:3.11.4')
    end

    Language::MODES.each do |mode|
      with_judge_languages(mode) do
        assert_not Language.submittable?('cpp'), mode
        assert_not Language.submittable?(''), mode
        assert_not Language.submittable?(nil), mode
      end
    end
  end

  test "legacy? is true only for the items of the legacy judge" do
    assert Language.legacy?('cpp23_gcc:12.2.0')
    assert_not Language.legacy?('cpp23')
    with_judge_languages('both') { assert Language.legacy?('cpp23_gcc:12.2.0') }
    with_judge_languages('new') { assert_not Language.legacy?('cpp23_gcc:12.2.0') }
  end

  test "code_testable? accepts only the key of an active item of the new judge" do
    # old（デフォルト）: 新しいジャッジの言語が無いので 0 件
    assert_empty Language.all.select { |l| Language.code_testable?(l['key']) }
    assert_not Language.code_testable?('cpp23_gcc:12.2.0')
    assert_not Language.code_testable?('cpp23')

    with_judge_languages('both') do
      assert Language.code_testable?('cpp23')
      assert_not Language.code_testable?('cpp23_gcc:12.2.0')
      assert_not Language.code_testable?('python:3.11.4')
    end

    with_judge_languages('new') do
      assert Language.code_testable?('cpp23')
      assert_not Language.code_testable?('cpp23_gcc:12.2.0')
    end

    Language::MODES.each do |mode|
      with_judge_languages(mode) do
        assert_not Language.code_testable?('cpp'), mode
        assert_not Language.code_testable?(''), mode
        assert_not Language.code_testable?(nil), mode
      end
    end
  end
end
