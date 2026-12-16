# frozen_string_literal: true

require 'spec_helper'
require 'etc'

# Requests with run_as through the agent process, as the Choria server runs
# it. Only root can switch to another user, as on a Choria server that runs
# as root, so the examples that switch users run only as root.
RSpec.describe 'the file_transfer agent with run_as' do
  include_context 'with an agent root'

  # The name is not ASCII, and the runner starts the agent without a locale,
  # like the server does.
  it 'fails a request for a user that the node does not have, names the user, and writes nothing' do
    reply = run_agent('put', { destination: destination, token: token, offset: 0, data: chunk('hello'), run_as: 'no-such-user-é' })

    expect(reply.statuscode).to eq(1)
    expect(reply.statusmsg).to eq('The user no-such-user-é cannot be found on this node')
    expect(reply.data).to eq({})
    expect(Dir.children(root)).to be_empty
  end

  describe 'as another user' do
    let(:nobody) { Etc.getpwnam('nobody') }

    before do
      skip('needs root to switch to another user') unless Process.euid.zero?
      # The user has to pass through the root, which mktmpdir made for its owner alone.
      File.chmod(0o755, root)
    end

    it 'writes the file as the user, who then owns it, and stays quiet' do
      owned = File.join(root, 'owned')
      Dir.mkdir(owned)
      File.chown(nobody.uid, nobody.gid, owned)
      delivered = File.join(owned, 'file.bin')

      reply = run_agent('put', { destination: delivered, token: token, offset: 0, data: chunk('hello'), final: true, sha256: sha256('hello'),
                                 run_as: 'nobody' })

      expect(reply.statuscode).to eq(0)
      expect(File.binread(delivered)).to eq('hello')
      expect([File.stat(delivered).uid, File.stat(delivered).gid]).to eq([nobody.uid, nobody.gid])
      expect(reply.stdout).to be_empty
      expect(reply.stderr).to be_empty
    end

    it 'refuses a destination whose directory the user may not write, and writes nothing there' do
      reply = run_agent('put', { destination: destination, token: token, offset: 0, data: chunk('hello'), run_as: 'nobody' })

      expect(reply.statuscode).to eq(1)
      expect(reply.statusmsg).to include('Errno::EACCES', temp_file)
      expect(Dir.children(root)).to be_empty
    end

    # Root's group may read the file, so an agent that kept root's groups
    # could read it too.
    it 'refuses to read a file that only root and its group may read' do
      source = File.join(root, 'secret.txt')
      File.write(source, 'secret')
      File.chmod(0o640, source)

      reply = run_agent('get', { path: source, offset: 0, max_bytes: 10, run_as: 'nobody' })

      expect(reply.statuscode).to eq(1)
      expect(reply.statusmsg).to include('Errno::EACCES', source)
      expect(reply.data).to eq({})
    end
  end
end
