
//
//  ContentView.swift
//  Phoof
//
//  Created by Ivan Yuantama Pradipta on 17/04/26.
//

import SwiftUI
import AVFoundation
import Combine


// Delete Duration

enum DeleteDuration: String, CaseIterable {
    case oneDay = "1 Day"
    case threeDays = "3 Days"
    case oneWeek = "1 Week"
    case oneMonth = "1 Month"
    case custom = "Choose Your Time"
    
    var days: Int? {
        switch self {
        case .oneDay: return 1
        case .threeDays: return 3
        case .oneWeek: return 7
        case .oneMonth: return 30
        case .custom: return nil
        }
    }
}

// Sort Option

enum SortOption: String, CaseIterable {
    case lifespanShortest = "Lifespan Shortest"
    case lifespanLongest = "Lifespan Longest"
    case takenNewest = "Taken Time Newest First"
    case takenOldest = "Taken Time Oldest First"
}

// CameraService (AVFoundation)

class CameraService: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    
    @Published var capturedImage: UIImage? = nil
    @Published var isFlashOn: Bool = false
    @Published var isFrontCamera: Bool = false
    @Published var isAuthorized: Bool = false
    @Published var errorMessage: String? = nil
    
    let session = AVCaptureSession()
    private var photoOutput = AVCapturePhotoOutput()
    private var deviceInput: AVCaptureDeviceInput?
    private var onPhotoCaptured: ((UIImage) -> Void)?
    
    override init() {
        super.init()
        checkPermission()
    }
    
    // Permission
    
    func checkPermission() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            isAuthorized = true
            configure()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    self?.isAuthorized = granted
                    if granted { self?.configure() }
                    else { self?.errorMessage = "Camera access denied. Enable it in Settings." }
                }
            }
        default:
            DispatchQueue.main.async {
                self.errorMessage = "Camera access denied. Enable it in Settings."
            }
        }
    }
    
    // Configure
    
    private func configure() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            self.session.sessionPreset = .photo
            
            guard
                let device = self.device(position: self.isFrontCamera ? .front : .back),
                let input  = try? AVCaptureDeviceInput(device: device)
            else {
                DispatchQueue.main.async { self.errorMessage = "Unable to access camera." }
                self.session.commitConfiguration()
                return
            }
            
            if self.session.canAddInput(input) {
                self.session.addInput(input)
                self.deviceInput = input
            }
            if self.session.canAddOutput(self.photoOutput) {
                self.session.addOutput(self.photoOutput)
            }
            
            self.session.commitConfiguration()
            self.session.startRunning()
        }
    }
    
    private func device(position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
    }
    
    // Flash
    
    func toggleFlash() { isFlashOn.toggle() }
    
    // Flip
    
    func toggleCamera() {
        isFrontCamera.toggle()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            if let current = self.deviceInput { self.session.removeInput(current) }
            
            let pos: AVCaptureDevice.Position = self.isFrontCamera ? .front : .back
            guard
                let dev = self.device(position: pos),
                let inp = try? AVCaptureDeviceInput(device: dev)
            else { self.session.commitConfiguration(); return }
            
            if self.session.canAddInput(inp) {
                self.session.addInput(inp)
                self.deviceInput = inp
            }
            self.session.commitConfiguration()
        }
    }
    
    // Capture
    
    func takePhoto(completion: @escaping (UIImage) -> Void) {
        onPhotoCaptured = completion
        let settings = AVCapturePhotoSettings()
        if let dev = deviceInput?.device, dev.hasFlash {
            settings.flashMode = isFlashOn ? .on : .off
        }
        photoOutput.capturePhoto(with: settings, delegate: self)
    }
    
    // Delegate
    
    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishProcessingPhoto photo: AVCapturePhoto,
                     error: Error?) {
        guard error == nil,
              let data  = photo.fileDataRepresentation(),
              let image = UIImage(data: data) else { return }
        DispatchQueue.main.async { [weak self] in
            self?.capturedImage = image
            self?.onPhotoCaptured?(image)
        }
    }
}

// Camera Preview (UIViewRepresentable)

struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession
    
    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.previewLayer.session      = session
        v.previewLayer.videoGravity = .resizeAspectFill
        return v
    }
    
    func updateUIView(_ uiView: PreviewView, context: Context) {}
}

final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

// Image Store

class ImageStore: ObservableObject {
    @Published var items: [ImageItem] = []
    
    func add(image: UIImage, daysToDeleted: Int) {
        let name = "IMG_\(Int(Date().timeIntervalSince1970))"
        items.append(ImageItem(image: image, name: name, timestamp: Date(), daysToDeleted: daysToDeleted))
    }
    
    func purgeExpired() { items.removeAll { $0.isExpired } }
    
    func sorted(by option: SortOption) -> [ImageItem] {
        switch option {
        case .lifespanShortest: return items.sorted { $0.timeToDelete < $1.timeToDelete }
        case .lifespanLongest: return items.sorted { $0.timeToDelete > $1.timeToDelete }
        case .takenNewest: return items.sorted { $0.timestamp > $1.timestamp }
        case .takenOldest: return items.sorted { $0.timestamp < $1.timestamp }
        }
    }
}





// ContentView

struct ContentView: View {
    
    @StateObject private var camera = CameraService()
    @StateObject private var store = ImageStore()
    
    @State private var selectedDuration: DeleteDuration = .threeDays
    @State private var showCustomPicker: Bool = false
    @State private var customDeleteDate: Date  = Date().addingTimeInterval(86400)
    @State private var sortOption: SortOption = .takenNewest
    @State private var shutterFlash: Bool  = false
    @State private var selectedItem: ImageItem? = nil
    @State private var showDetail: Bool = false
    
    private var effectiveDays: Int {
        if selectedDuration == .custom {
            let diff = Calendar.current.dateComponents([.day], from: Date(), to: customDeleteDate).day ?? 1
            return max(1, diff)
        }
        return selectedDuration.days ?? 1
    }
    
    private func totalPhotoCount() -> Int {
        self.store.items.count
    }
    
    var body: some View {
        TabView {
            
            // ────────── CAMERA TAB ──────────
            Tab("Photos", systemImage: "camera") {
                ZStack {
                    Color.black.ignoresSafeArea()
                    
                    if let err = camera.errorMessage {
                        VStack(spacing: 16) {
                            Image(systemName: "camera.slash")
                                .font(.system(size: 48))
                                .foregroundColor(.gray)
                            Text(err)
                                .foregroundColor(.gray)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 32)
                        }
                    } else {
                        VStack(spacing: 0) {
                            
                            HStack {
                                Button { camera.toggleFlash() } label: {
                                    Image(systemName: camera.isFlashOn ? "bolt.fill" : "bolt.slash.fill")
                                        .font(.system(size: 20))
                                        .frame(width: 25, height: 35)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(camera.isFlashOn ? .yellow : .black)
                                .animation(.easeInOut(duration: 0.2), value: camera.isFlashOn)
                                
                                Spacer()
                                
                                Text(selectedDuration == .custom
                                     ? "Delete \(customDeleteDate.formatted(date: .abbreviated, time: .omitted))"
                                     : "\(selectedDuration.rawValue) Delete"
                                )
                                .fontWeight(.regular)
                                .font(.system(size: 20))
                                .foregroundColor(.white)
                                
                                Spacer()
                                
                                Menu {
                                    ForEach(DeleteDuration.allCases, id: \.self) { d in
                                        Button(d.rawValue) {
                                            selectedDuration = d
                                        }
                                    }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 20))
                                        .frame(width: 25, height: 35)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(.black)
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, 8)
                            
                            Spacer()
                            
                            ZStack {
                                CameraPreviewView(session: camera.session)
                                    .cornerRadius(20)
                                
                                RoundedRectangle(cornerRadius: 20)
                                    .fill(Color.white)
                                    .opacity(shutterFlash ? 0.6 : 0)
                                    .animation(.easeOut(duration: 0.15), value: shutterFlash)
                            }
                            .padding(.horizontal, 10)
                            .frame(maxWidth: .infinity)
                            .frame(height: 520)
                            
                            Spacer()
                            
                            HStack {
                                Spacer()
                                    .frame(width: 50, height: 50)
                                
                                Spacer()
                                
                                Button {
                                    shutterFlash = true
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                                        shutterFlash = false
                                    }
                                    camera.takePhoto { image in
                                        store.add(image: image, daysToDeleted: effectiveDays)
                                    }
                                } label: {
                                    ZStack {
                                        Circle()
                                            .stroke(Color.white, lineWidth: 4)
                                            .frame(width: 76, height: 76)
                                        Circle()
                                            .fill(Color.white)
                                            .frame(width: 62, height: 62)
                                    }
                                }
                                
                                Spacer()
                                
                                Button { camera.toggleCamera() } label: {
                                    Image(systemName: "arrow.triangle.2.circlepath.camera")
                                        .font(.system(size: 26))
                                        .foregroundColor(.white)
                                        .frame(width: 50, height: 50)
                                }
                            }
                            .padding(.horizontal, 28)
                            .padding(.bottom, 16)
                        }
                    }
                }
            }
            
            // ────────── ALBUM TAB ──────────
            Tab("Albums", systemImage: "photo.on.rectangle") {
                NavigationStack {
                    let columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 8) {
                            ForEach(store.sorted(by: sortOption)) { item in
                                ZStack {
                                    Image(uiImage: item.image)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 120, height: 120)
                                        .clipped()
                                        .cornerRadius(8)
                                    
                                    VStack {
                                        Spacer()
                                        Text(item.timeLeftLabel)
                                            .font(.system(size: 12))
                                            .foregroundColor(.white)
                                            .frame(maxWidth: .infinity)
                                            .background(
                                                (item.isExpired ? Color.red : Color.black)
                                                    .opacity(0.6)
                                                    .frame(width: 120, height: 14)
                                                    .cornerRadius(7)
                                            )
                                    }
                                    
                                    
                                }
                                .onTapGesture {
                                    selectedItem = item
                                    showDetail = true
                                }
                            }
                        }
                        .padding(10)
                    }
                    .navigationTitle("Library")
                    .navigationSubtitle(Text(totalPhotoCount().description + " Photos"))
                    .toolbarTitleDisplayMode(.inlineLarge)
                    .toolbar {
                        ToolbarItem(placement: .primaryAction) {
                            Menu {
                                ForEach(SortOption.allCases, id: \.self) { opt in
                                    Button(opt.rawValue) { sortOption = opt }
                                }
                            } label: {
                                Image(systemName: "line.3.horizontal.decrease")
                            }
                        }
                        ToolbarItem(placement: .navigationBarLeading) {
                            Button(role: .destructive) { store.purgeExpired() } label: {
                                Label("Purge Expired", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showCustomPicker) {
            NavigationStack {
                Form {
                    DatePicker("Delete After",
                               selection: $customDeleteDate,
                               in: Date()...,
                               displayedComponents: [.date])
                    .datePickerStyle(.graphical)
                }
                .navigationTitle("Choose Delete Time")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showCustomPicker = false }
                    }
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            selectedDuration = .threeDays
                            showCustomPicker = false
                        }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $showDetail) {
            if let item = selectedItem {
                ImageDetailView(image: item.image)
            }
        }
        .onChange(of: selectedDuration) { _, newValue in
            if newValue == .custom {
                showCustomPicker = true
            }
        }
    }
}

struct ImageDetailView: View {
    @State private var showToast = false
    
    let image: UIImage
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .padding()
            
            if showToast {
                VStack {
                    Spacer()
                    
                    Label("Saved", systemImage: "checkmark.circle.fill")
                        .foregroundColor(.black)
                        .font(.system(size: 14, weight: .medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.white)
                        .cornerRadius(12)
                        .padding(.bottom, 140)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .animation(.easeInOut, value: showToast)
            }
            
            VStack {
                Spacer()
                
                HStack(spacing: 16) {
                    
                    Button {
                        saveImageToGallery()
                    } label: {
                        Label("Save", systemImage: "square.and.arrow.down")
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.black.opacity(0.7))
                            .cornerRadius(12)
                    }
                    
                    Button {
                        dismiss()
                    } label: {
                        Label("Close", systemImage: "xmark")
                            .foregroundColor(.black)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.white)
                            .cornerRadius(12)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 60)
            }
        }
    }
    
    func saveImageToGallery() {
        UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
        
        showToast = true
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            showToast = false
            dismiss()
        }
    }
}
// MARK: - Preview

#Preview {
    ContentView()
}
