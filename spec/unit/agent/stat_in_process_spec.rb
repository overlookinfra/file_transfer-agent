# frozen_string_literal: true

require 'spec_helper'

load AGENT unless defined?(FileTransfer::Agent)

# These examples cover the path check with the separators of Windows, which
# no run of the agent process on this host can show. Each path begins with
# a slash, since a path with a drive letter is not absolute on this host.
RSpec.describe 'the file_transfer stat action in process' do
  describe 'on Windows' do
    before do
      stub_const('FileTransfer::WINDOWS', true)
      stub_const('FileTransfer::SEPARATORS', ['/', '\\'])
    end

    # A check that looks for one separator at a time would accept the first
    # 2 paths, since they mix both.
    {
      'a .. component between a backslash and a slash' => '/srv\\../file.txt',
      'a slash behind a backslash' => '/srv\\/file.txt',
      'a trailing backslash' => '/srv\\',
    }.each do |description, path|
      it "refuses a path with #{description}" do
        reply = FileTransfer::Agent.new({ 'action' => 'stat', 'data' => { 'path' => path } }).reply

        expect(reply['statuscode']).to eq(4)
        expect(reply['statusmsg']).to include('The path input must not have a . or .. component or a doubled or trailing separator')
      end
    end
  end
end
