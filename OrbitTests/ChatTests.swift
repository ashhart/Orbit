import Foundation
import HarborBridge
import XCTest
import UIKit
@testable import Orbit

@MainActor final class ChatTests: XCTestCase {
    func testSplitUTF8AndMultiplePackets() throws {
        var framer = ChatFramer()
        var received: [ChatPacket] = []
        let epoch = UUID()
        let data = Data("""
        {"type":"item","epoch":"\(epoch)","item":{"id":"x","kind":"assistant","body":"Sending 🛰️\\nreply"}}
        {"type":"state","epoch":"\(epoch)","running":true}

        """.utf8)
        for byte in data { try framer.feed([byte]) { received.append($0) } }
        try framer.feed(data) { received.append($0) }
        XCTAssertEqual(received.count, 4)
        XCTAssertEqual(received[0].item?.body, "Sending 🛰️\nreply")
        XCTAssertEqual(received[1].epoch, epoch)
        XCTAssertEqual(received[3].running, true)
    }

    func testRejectInvalidFramesAndOversizeInput() throws {
        var framer = ChatFramer()
        XCTAssertThrowsError(try framer.feed(Data("[]\n".utf8)) { _ in XCTFail() })
        var huge = ChatFramer()
        XCTAssertThrowsError(try huge.feed(Data(repeating: 33, count: 1_048_577)) { _ in XCTFail() })
        let id = UUID()
        let long = ChatRequest(op: .send, epoch: id, text: String(repeating: "é", count: 16001))
        XCTAssertThrowsError(try long.line())
        let image = ChatRequest(op: .send, epoch: id, text: "", photo: Data(count: ChatRequest.photoLimit + 1))
        XCTAssertThrowsError(try image.line())
    }

    func testWireEscapesThePromptAsData() throws {
        let prompt = "Quotes, '\" \\ \n$HOME ; echo zürich"
        let req = ChatRequest(op: .send, epoch: UUID(), text: prompt, photo: Data([255, 216, 255, 217]))
        let data = try req.line()
        XCTAssertEqual(data.filter { $0 == 10 }.count, 1)
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(obj["text"] as? String, prompt)
        XCTAssertEqual(obj["photo"] as? String, req.photo?.base64EncodedString())
    }

    func testItemReplacementAndSessionBoundaries() throws {
        let workspace = Workspace(name: "Demo", kind: .agent, directory: "~", username: "demo")
        let chat = ChatStore(workspace: workspace)
        let epoch = UUID()
        let intro = ChatMessage(id: "q", kind: .user, body: "Question")
        chat.receive(ChatPacket(type: .ready, epoch: epoch, workspace: workspace.id, version: 1, items: [intro]))
        XCTAssertTrue(chat.online)
        let start = ChatMessage(id: "a", kind: .assistant, body: "Ch", live: true)
        let complete = ChatMessage(id: "a", kind: .assistant, body: "Chat", live: false)
        chat.receive(ChatPacket(type: .item, epoch: epoch, item: start))
        chat.receive(ChatPacket(type: .item, epoch: epoch, item: complete))
        chat.receive(ChatPacket(type: .item, epoch: epoch, item: complete))
        chat.receive(ChatPacket(type: .item, epoch: UUID(), item: start))
        XCTAssertEqual(chat.rows, [intro, complete])
        chat.draft = "Private draft"
        chat.photo = Data([0, 1])
        chat.receive(ChatPacket(type: .ready, epoch: UUID(), workspace: workspace.id, version: 1, items: []))
        XCTAssertTrue(chat.rows.isEmpty)
        XCTAssertTrue(chat.draft.isEmpty)
        XCTAssertNil(chat.photo)
        chat.receive(ChatPacket(type: .ready, epoch: UUID(), workspace: UUID(), version: 1, items: [intro]))
        XCTAssertFalse(chat.online)
        XCTAssertTrue(chat.rows.isEmpty)
    }

    func testWaitingDisablesComposer() {
        let workspace = Workspace(name: "Demo", kind: .agent, directory: "~", username: "demo")
        let chat = ChatStore(workspace: workspace)
        let epoch = UUID()
        chat.draft = "Check"
        XCTAssertFalse(chat.canSend)
        chat.receive(ChatPacket(type: .ready, epoch: epoch, workspace: workspace.id, version: 1, items: []))
        XCTAssertTrue(chat.canSend)
        let item = ChatApproval(id: "1", name: "read", text: "Read?", command: "", answerable: false)
        chat.receive(ChatPacket(type: .state, epoch: epoch, approvals: [item]))
        XCTAssertFalse(chat.canSend)
        chat.decide(item, allow: true, in: epoch)
        XCTAssertNil(chat.pending)
        chat.receive(ChatPacket(type: .state, epoch: epoch, waiting: true))
        XCTAssertFalse(chat.canSend)
        chat.receive(ChatPacket(type: .state, epoch: epoch, running: true))
        XCTAssertTrue(chat.canSend)
        chat.pause()
        XCTAssertFalse(chat.canSend)
        XCTAssertEqual(chat.draft, "Check")
    }

    func testMarkdownAndPartialFences() {
        let code = "let a = 1\nlet b = 2"
        let text = "# Title\n\nOne **two**\n- Three\n1. Four\n> Quote\n~~~swift\n" + code
        let expected: [ChatBlock] = [.heading("Title", 1), .prose("One **two**"), .list("•", "Three"),
                                     .list("1.", "Four"), .quote("Quote"), .code("swift", code)]
        XCTAssertEqual(ChatBlock.parse(text), expected)
        XCTAssertEqual(ChatBlock.parse(text + "\n~~~"), expected)
    }

    func testSlashCommandsAndQuotedFileReferences() {
        XCTAssertEqual(ChatShortcut.matching("/MoD").map(\.id), ["/model"])
        XCTAssertTrue(ChatShortcut.matching("/terminal").isEmpty)
        XCTAssertNil(ChatShortcut.mention("user@host"))
        XCTAssertNil(ChatShortcut.mention("read @file "))
        XCTAssertEqual(ChatShortcut.mention("Check\n@Rés"), "@Rés")
        XCTAssertEqual(ChatShortcut.inserting(path: "Views/Résumé 1.swift", for: "@Rés", in: "Check\n@Rés"),
                       "Check\n@\"Views/Résumé 1.swift\" ")
        XCTAssertEqual(ChatShortcut.inserting(path: "Demo.swift", for: nil, in: "Review"), "Review @Demo.swift ")
    }

    func testReconnectRechecksExtensionAndKeepsTheDraftForItsWorkspace() throws {
        let board = Workspaces(book: WorkspaceBook(macID: UUID()))
        let workspace = Workspace(name: "Demo", kind: .agent, directory: "~", username: "demo")
        let ready = ChatPacket(type: .ready, epoch: UUID(), workspace: workspace.id, version: 1, items: [])
        board.configureChat(for: workspace, available: true)
        let original = try XCTUnwrap(board.chat)
        original.receive(ready)
        original.draft = "Work in progress"
        board.offline()
        board.configureChat(for: workspace, available: false)
        XCTAssertNil(board.chat)
        board.configureChat(for: Workspace(name: "Shell", kind: .shell, directory: "~", username: "demo"), available: true)
        XCTAssertNil(board.chat)
        board.configureChat(for: workspace, available: true)
        let resumed = try XCTUnwrap(board.chat)
        resumed.receive(ready)
        XCTAssertEqual(resumed.draft, "Work in progress")
    }

    func testDraftIsRestoredOnlyForTheSameDialog() throws {
        let workspace = Workspace(name: "Demo", kind: .agent, directory: "~", username: "demo")
        let chat = ChatStore(workspace: workspace)
        let epoch = UUID()
        let hello = ChatPacket(type: .ready, epoch: epoch, workspace: workspace.id, version: 1, items: [])
        chat.receive(hello)
        chat.draft = "Finish the test"
        chat.photo = Data([1, 2, 3])
        let draft = try XCTUnwrap(chat.currentDraft)
        let next = ChatStore(workspace: workspace)
        next.restore(draft)
        next.receive(hello)
        XCTAssertEqual(next.draft, chat.draft)
        XCTAssertEqual(next.photo, chat.photo)
        next.receive(ChatPacket(type: .ready, epoch: UUID(), workspace: workspace.id, version: 1, items: []))
        XCTAssertNil(next.photo)
        XCTAssertEqual(next.draft,"")
    }

    func testPanelNumbersAndIncompatibleExtension() async throws {
        let workspace = Workspace(name: "Demo", kind: .agent, directory: "~", username: "demo")
        let chat = ChatStore(workspace: workspace)
        let epoch = UUID()
        chat.receive(ChatPacket(type: .ready, epoch: epoch, workspace: workspace.id, version: 1, items: []))
        XCTAssertFalse(chat.enhanced)
        chat.show(.sessions)
        XCTAssertNil(chat.sheet)
        XCTAssertTrue(chat.notice?.contains("/reload") == true)
        var panel = ChatPanel(version: 2, title: "New Conversation", tokens: 90, window: 100)
        chat.receive(ChatPacket(type: .state, epoch: epoch, panel: panel))
        XCTAssertTrue(chat.enhanced)
        XCTAssertEqual(chat.displayTitle, "New Conversation")
        XCTAssertEqual(chat.panel?.fraction, 0.9)
        panel.tokens = 250
        XCTAssertEqual(panel.fraction, 1)
        panel.window = 0
        XCTAssertNil(panel.fraction)
        chat.show(.models)
        XCTAssertEqual(chat.sheet, .models)
        chat.pause()
        XCTAssertNil(chat.sheet)
    }

    func testControlEnvelopeIsTypedAndBoundToSession() throws {
        let epoch = UUID()
        let answer = ChatAnswer(id: "1", text: "Value\nand a second line", options: ["0"])
        let send = ChatRequest(op: .control, epoch: epoch, command: "answer", target: "question", answers: [answer])
        let line = try send.line()
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: line) as? [String: Any])
        XCTAssertEqual(json["epoch"] as? String, epoch.uuidString)
        XCTAssertEqual(json["command"] as? String, "answer")
        XCTAssertEqual(line.filter { $0 == 10 }.count, 1)
        let incoming = Data("""
        {"type":"result","ticket":"\(send.ticket)","epoch":"\(epoch)","code":"ok","payload":{"entries":[{"id":"0","title":"Model"}]}}
        """.utf8)
        let packet = try JSONDecoder().decode(ChatPacket.self, from: incoming)
        XCTAssertEqual(packet.ticket, send.ticket)
        XCTAssertEqual(packet.payload?.entries?.first?.title,"Model")
    }

    func testPhotoResizing() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let source = UIGraphicsImageRenderer(size: .init(width: 3000, height: 1500), format: format).pngData { context in
            UIColor.red.setFill()
            context.fill(.init(x: 0, y: 0, width: 3000, height: 1500))
        }
        let jpeg = try await ChatPhoto.jpeg(source)
        XCTAssertLessThanOrEqual(jpeg.count, ChatRequest.photoLimit)
        XCTAssertTrue(jpeg.starts(with: [255, 216, 255]))
        let result = try XCTUnwrap(UIImage(data: jpeg))
        XCTAssertEqual(result.size.width, 2048)
        XCTAssertEqual(result.size.height, 1024)
    }
}

extension LoopbackTests {
    func testChatOnVerifiedWorkspaceChannel() async throws {
        try await checkAgentWorkspace(withChat: true)
    }

    func testAgentWithoutChatExtensionOpensInTerminal() async throws {
        try await checkAgentWorkspace(withChat: false)
    }

    private func checkAgentWorkspace(withChat: Bool) async throws {
        try fixture()
        let target = mac
        let book = WorkspaceBook(macID: target.id)
        let session = Session(Launch(mac: target, service: .workspaces, only: .local, openOMP: true))
        defer { session.close(); book.clear(); try? Vault.remove(target.pinID) }
        session.submit(username: withChat ? login : "terminal-only", password: password, remember: false)
        try await until("Verify the SSH host key") {
            if case .verify = session.phase { return true }
            return false
        }
        session.trust()
        let board = try XCTUnwrap(session.workspaces)
        try await until("Workspace inventory") { board.inventory != nil && board.busy == nil }
        board.create(name: "Agent", kind: .agent, plan: try AgentLaunch(surface: .ternPlain))
        try await until("Attach to the existing tmux pane") { board.attached && session.console != nil }
        XCTAssertEqual(board.inventory?.hasChat, withChat)
        guard withChat else {
            XCTAssertNil(board.chat)
            return
        }
        let chat = try XCTUnwrap(board.chat)
        defer { chat.pause() }
        chat.connect(session.ssh)
        try await until("Initialize chat") { chat.online }
        let id = chat.epoch
        XCTAssertTrue(chat.older)
        chat.previousPage()
        try await until("Earlier messages") { !chat.fetching }
        XCTAssertEqual(chat.rows.first?.body, "This is the start of the conversation.")
        XCTAssertFalse(chat.older)
        chat.draft = "Check the photo\n🛰️ $(echo ok) 'name'"
        chat.photo = Data(repeating: 0x7f, count: ChatRequest.photoLimit)
        chat.submit()
        try await until("Send photo") { chat.pending == nil }
        XCTAssertNil(chat.photo)
        XCTAssertEqual(chat.rows.last(where: { $0.kind == .user })?.images, 1)
        try await until("Partial response") { chat.rows.last?.live == true }
        let partial = chat.rows.last?.id
        try await until("Full response") { !chat.running && chat.rows.last?.live == false }
        XCTAssertEqual(chat.rows.last?.id, partial)
        XCTAssertEqual(chat.rows.last?.body, "Done. Project restored.")
        chat.draft = "drop-test"
        chat.submit()
        try await until("Channel dropped") { !chat.online }
        XCTAssertEqual(chat.draft, "drop-test")
        XCTAssertNotNil(chat.notice)
        XCTAssertTrue(board.attached)
        chat.connect(session.ssh)
        try await until("Reconnect chat") { chat.online }
        XCTAssertEqual(chat.epoch, id)
        XCTAssertEqual(chat.draft, "drop-test")
        XCTAssertEqual(chat.rows.last?.id, partial)
        XCTAssertEqual(chat.rows.filter { $0.body == "drop-test" }.count, 0)
        let terminal = try XCTUnwrap(session.console?.view)
        terminal.send(txt: "still-here\r")
        try await until("Terminal remains attached") {
            String(decoding: terminal.getBufferAsData(), as: UTF8.self).contains("echo still-here")
        }
    }
}
