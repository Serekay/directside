import SwiftUI
import UIKit

struct ImportedIPAInstallView:View {
    @EnvironmentObject var engine:Engine
    let app:ImportedIPA
    @ObservedObject var connection:Connection
    let close:()->Void
    @State private var sharing=false
    @State private var shareFile:URL?
    var body:some View {
        Form {
            Section {
                Label(app.name,systemImage:"app.fill").font(.headline)
                if let version=app.version {Text(version).foregroundStyle(.secondary)}
            }
            Section(L("Installieren in")) {
                Button {engine.installImportedIPA(peer:connection.peer,port:connection.port);close()} label:{Label(L("Auf diesem Gerät"),systemImage:"iphone")}
                    .disabled(!engine.canSign || !engine.pairingReady || engine.busy)
                if engine.liveContainerInstalled {
                    Button {
                        do {
                            let directory=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("LiveContainerTransfers",isDirectory:true)
                            let file=try ImportedIPATransfer.prepare(app.file,in:directory)
                            try FileManager.default.setAttributes([.protectionKey:FileProtectionType.completeUntilFirstUserAuthentication],ofItemAtPath:file.path)
                            shareFile=file;sharing=true
                        }catch {engine.fail(error.localizedDescription)}
                    } label:{Label(L("In LiveContainer"),systemImage:"square.stack.3d.up")}.disabled(engine.busy)
                }else {
                    NavigationLink {LiveContainerSettings(connection:connection)} label:{Label(L("LiveContainer einrichten"),systemImage:"square.stack.3d.up")}
                }
            }
            Section {Button(L("Abbrechen"),role:.cancel){engine.cancelIPAImport();close()}}
        }.navigationTitle(L("IPA installieren"))
        .sheet(isPresented:$sharing) {
            if let file=shareFile {IPAFileShare(file:file) {completed,error in
                sharing=false
                if let error {engine.fail(error.localizedDescription)}
                else if completed {engine.cancelIPAImport();close()}
            }}
        }
    }
}

/// The system grants the receiving app access to the file. A file:// URL inside
/// a LiveContainer URL scheme would not grant access to DirectSide's sandbox.
private struct IPAFileShare:UIViewControllerRepresentable {
    let file:URL
    let completion:(Bool,Error?)->Void
    func makeUIViewController(context:Context)->UIActivityViewController {
        let controller=UIActivityViewController(activityItems:[file],applicationActivities:nil)
        controller.completionWithItemsHandler={_,completed,_,error in
            Task {@MainActor in completion(completed,error)}
        }
        if let popover=controller.popoverPresentationController {
            popover.sourceView=controller.view
            popover.sourceRect=CGRect(x:controller.view.bounds.midX,y:controller.view.bounds.midY,width:1,height:1)
            popover.permittedArrowDirections=[]
        }
        return controller
    }
    func updateUIViewController(_ controller:UIActivityViewController,context:Context) {}
}
