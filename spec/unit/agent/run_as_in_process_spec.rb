# frozen_string_literal: true

require 'spec_helper'
require 'etc'

load AGENT unless defined?(FileTransfer::Agent)

# These examples cover what no run of the agent process can show without
# root. That is the steps of the switch and their order, a switch that the
# system refuses, the Windows refusal, and the reply file that the agent
# opens before the switch. The switch is stubbed and records each step.
RSpec.describe 'the file_transfer agent with run_as in process' do
  let(:workdir) { Dir.mktmpdir('file_transfer-run-as') }
  let(:destination) { File.join(workdir, 'file.bin') }
  let(:data) { { 'destination' => destination, 'token' => '0123456789abcdef', 'offset' => 0, 'data' => ['hello'].pack('m0'), 'run_as' => 'deploy' } }
  let(:agent) { FileTransfer::Agent.new({ 'action' => 'put', 'data' => data }) }
  let(:steps) { [] }

  before do
    allow(Etc).to receive(:getpwnam).with('deploy').and_return(instance_double(Etc::Passwd, name: 'deploy', uid: 1001, gid: 1002))
    allow(Process).to receive(:initgroups) { |name, gid| steps << "initgroups #{name} #{gid}" }
    allow(Process::GID).to receive(:change_privilege) { |gid| steps << "gid #{gid}" }
    allow(Process::UID).to receive(:change_privilege) { |uid| steps << "uid #{uid}" }
    allow(agent).to receive(:put).and_wrap_original do |original|
      steps << 'put'
      original.call
    end
  end

  after { FileUtils.remove_entry_secure(workdir) }

  it 'switches to the user, groups first, before the action touches any path' do
    reply = agent.reply

    expect(reply).to eq('statuscode' => 0, 'statusmsg' => 'OK', 'data' => { 'bytes' => 5, 'size' => 5, 'sha256' => nil })
    expect(steps).to eq(['initgroups deploy 1002', 'gid 1002', 'uid 1001', 'put'])
  end

  context 'without run_as' do
    let(:data) { super().except('run_as') }

    it 'runs the action and switches nothing' do
      reply = agent.reply

      expect(reply['statuscode']).to eq(0)
      expect(steps).to eq(['put'])
    end
  end

  it 'answers the system refusal of the switch and leaves the action undone, as on a server that is not root' do
    allow(Process).to receive(:initgroups).and_raise(Errno::EPERM, 'initgroups')

    reply = agent.reply

    expect(reply['statuscode']).to eq(1)
    expect(reply['statusmsg']).to eq('Errno::EPERM: Operation not permitted - initgroups')
    expect(steps).to be_empty
    expect(Dir.children(workdir)).to be_empty
  end

  it 'refuses run_as on Windows before anything runs' do
    stub_const('FileTransfer::WINDOWS', true)

    reply = agent.reply

    expect(reply['statuscode']).to eq(4)
    expect(reply['statusmsg']).to eq('The run_as input is not supported on Windows')
    expect(Etc).not_to have_received(:getpwnam)
    expect(steps).to be_empty
    expect(Dir.children(workdir)).to be_empty
  end

  # Root may open a file whatever its mode, so moving the reply file away at
  # the switch stands in for the user, who cannot open it. An agent that
  # opened it before the switch still writes to it.
  it 'writes the reply to the file that the server created, which it opens before the switch' do
    request_path = File.join(workdir, 'request.json')
    reply_path = File.join(workdir, 'reply.json')
    moved_path = File.join(workdir, 'reply.moved')
    File.write(request_path, JSON.generate('action' => 'put', 'data' => data))
    File.write(reply_path, '')
    allow(Process::UID).to receive(:change_privilege) { File.rename(reply_path, moved_path) }

    FileTransfer.run('CHORIA_EXTERNAL_REQUEST' => request_path, 'CHORIA_EXTERNAL_REPLY' => reply_path, 'CHORIA_EXTERNAL_PROTOCOL' => RPC_PROTOCOL)

    expect(JSON.parse(File.read(moved_path))).to eq('statuscode' => 0, 'statusmsg' => 'OK', 'data' => { 'bytes' => 5, 'size' => 5, 'sha256' => nil })
  end

  # A full disk can refuse a large reply after part of it reached the file.
  it 'writes only the failure reply when the reply could not be written in full' do
    request_path = File.join(workdir, 'request.json')
    reply_path = File.join(workdir, 'reply.json')
    File.write(request_path, JSON.generate('action' => 'put', 'data' => data))
    allow(File).to receive(:open).and_call_original
    allow(File).to receive(:open).with(reply_path, any_args).and_wrap_original do |original, *args, &block|
      original.call(*args) do |file|
        failed = false
        allow(file).to receive(:write).and_wrap_original do |write, text|
          next write.call(text) if failed

          failed = true
          write.call(text[0, text.length / 2])
          raise Errno::ENOSPC, 'the disk'
        end
        block.call(file)
      end
    end

    expect { FileTransfer.run('CHORIA_EXTERNAL_REQUEST' => request_path, 'CHORIA_EXTERNAL_REPLY' => reply_path, 'CHORIA_EXTERNAL_PROTOCOL' => RPC_PROTOCOL) }
      .to output(/\AThe file_transfer agent raised Errno::ENOSPC: No space left on device - the disk\n/).to_stderr
    expect(JSON.parse(File.read(reply_path))).to eq('statuscode' => 5, 'statusmsg' => 'Errno::ENOSPC: No space left on device - the disk', 'data' => {})
  end
end
