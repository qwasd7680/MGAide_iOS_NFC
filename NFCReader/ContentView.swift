//
//  ContentView.swift
//  NFCReader
//
//  Created by 周敬博 on 2026/1/16.
//

import SwiftUI
import CoreNFC
import Combine

// --- 核心逻辑类 ---
class NFCHCEHandler: NSObject, ObservableObject, NFCTagReaderSessionDelegate {
	// 使用 @Published 通知 SwiftUI 更新 UI
	@Published var receivedJSON: String = "等待读取..."
	var session: NFCTagReaderSession?
	private let targetAID: [UInt8] = [0xF0, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06]

	override init() {
		super.init()
	}

	func startScanning() {
		session?.invalidate()
		
		guard NFCTagReaderSession.readingAvailable else {
			self.receivedJSON = "此设备硬件不支持 NFC"
			return
		}

		session = NFCTagReaderSession(pollingOption: .iso14443, delegate: self, queue: nil)
		session?.alertMessage = "正在建立名片传输通道..."
		session?.begin()
	}
	func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {
	}
	func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
		DispatchQueue.main.async {
			self.receivedJSON = "扫描停止: \(error.localizedDescription)"
		}
	}
	func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
		guard let firstTag = tags.first, case let .iso7816(isoTag) = firstTag else { return }

		session.connect(to: firstTag) { error in
			Task {
				do {
					let aid = Data([0xF0, 0x01, 0x02, 0x03, 0x04, 0x05, 0x07])
					let select = NFCISO7816APDU(instructionClass: 0x00, instructionCode: 0xA4, p1Parameter: 0x04, p2Parameter: 0x00, data: aid, expectedResponseLength: -1)
					let (_, sw1, sw2) = try await isoTag.sendCommand(apdu: select)
					guard sw1 == 0x90 && sw2 == 0x00 else {
						session.invalidate(errorMessage: "握手失败")
						return
					}
					let myJson = "{\"id\":\"123\",\"name\":\"iOS用户\",\"signature\":\"来自iPhone的交换\"}"
					try await self.pushMyCard(isoTag: isoTag, myJson: myJson)
					DispatchQueue.main.async {
						self.receivedJSON = "交换成功！"
					}
					session.alertMessage = "名片交换完成"
					session.invalidate()
					
				} catch {
					session.invalidate(errorMessage: "通讯中断: \(error.localizedDescription)")
				}
			}
		}
	}

	func pushMyCard(isoTag: NFCISO7816Tag, myJson: String) async throws {
		let data = myJson.data(using: .utf8)!
		let chunkSize = 200
		let totalChunks = Int(ceil(Double(data.count) / Double(chunkSize)))
		
		for i in 0..<totalChunks {
			let start = i * chunkSize
			let end = min(start + chunkSize, data.count)
			let chunk = data[start..<end]
			var payload = Data()
			payload.append(UInt8((totalChunks >> 8) & 0xFF))
			payload.append(UInt8(totalChunks & 0xFF))
			payload.append(chunk)
			
			let apdu = NFCISO7816APDU(
				instructionClass: 0x80,
				instructionCode: 0x21,
				p1Parameter: UInt8(i),
				p2Parameter: 0x00,
				data: payload,
				expectedResponseLength: -1
			)
			
			let (_, sw1, sw2) = try await isoTag.sendCommand(apdu: apdu)
			if sw1 != 0x90 || sw2 != 0x00 { throw NSError(domain: "NFC", code: -1) }
		}
	}
}

// --- 界面层 ---
struct ContentView: View {
	@StateObject private var nfcHandler = NFCHCEHandler()

	var body: some View {
		VStack(spacing: 20) {
			Text("NFC HCE 名片交换")
				.font(.title).bold()
			
			VStack(alignment: .leading) {
				Text("读取到的 JSON 数据：")
					.font(.caption)
					.foregroundColor(.secondary)
				
				ScrollView {
					Text(nfcHandler.receivedJSON)
						.font(.system(.body, design: .monospaced))
						.frame(maxWidth: .infinity, alignment: .leading)
						.padding()
				}
				.background(Color(.systemGray6))
				.cornerRadius(10)
			}
			.padding()

			Button(action: {
				nfcHandler.startScanning()
			}) {
				Text("开启 NFC 扫描")
					.fontWeight(.bold)
					.foregroundColor(.white)
					.padding()
					.frame(maxWidth: .infinity)
					.background(Color.blue)
					.cornerRadius(12)
			}
			.padding(.horizontal, 40)
		}
	}
}
