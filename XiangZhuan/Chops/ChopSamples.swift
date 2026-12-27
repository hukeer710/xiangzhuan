#if DEBUG
import SwiftUI

/// 印章样品：先看三枚的样子，定了再做印谱。只在调试版里有，用启动参数 `-chopSamples` 打开。
///
/// 后面可以跟 "第几枚 第几档 face"，例如 `-chopSamples "0 2 face"`：第一枚的玉印，印面朝人。
struct ChopSamples: View {
    static let request = UserDefaults.standard.string(forKey: "chopSamples")

    let scene: IncenseScene
    @State private var stage = ChopStage()
    @State private var haptics = Haptics()
    @State private var index = 0
    @State private var grade = ChopGrade.stone
    @State private var isFaceUp = false

    private var design: ChopDesign { ChopDesign.samples[index] }

    var body: some View {
        let face = design.face(grade)
        VStack(spacing: 0) {
            ChopStageView(design: design, grade: grade, stage: stage, scene: scene)
                .ignoresSafeArea(edges: .top)
            VStack(spacing: 14) {
                VStack(spacing: 5) {
                    Text(face.name).font(.title.bold())
                    Text(face.rule).font(.subheadline).foregroundStyle(.secondary)
                    Text(design.note.joined(separator: " · ")).font(.footnote).foregroundStyle(.tertiary)
                }
                if design.grades.count > 1 {
                    Picker("印材", selection: $grade) {
                        ForEach(design.grades) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                HStack(spacing: 12) {
                    Button(isFaceUp ? "立起来" : "看印面", systemImage: "rotate.3d") {
                        stage.turnOver(!stage.isFaceUp)
                    }
                    .buttonStyle(.bordered)
                    Button("盖印", systemImage: "arrow.down.to.line") {
                        stage.stamp()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .controlSize(.large)
                Picker("样品", selection: $index) {
                    ForEach(ChopDesign.samples.indices, id: \.self) { i in
                        Text("\(ChopDesign.samples[i].category) · \(ChopDesign.samples[i].faces[0].name)").tag(i)
                    }
                }
                .pickerStyle(.segmented)
            }
            .padding(20)
        }
        .background(Color(red: 0.07, green: 0.055, blue: 0.045))
        .tint(Color(red: 0.72, green: 0.22, blue: 0.16))
        .onChange(of: index) {
            grade = .stone
        }
        .onAppear {
            stage.onContact = { haptics.thud() }
            // 视图更新到一半时不能改状态，等这一轮结束。
            stage.onTurnOver = { up in Task { @MainActor in isFaceUp = up } }
            let words = (Self.request ?? "").split(separator: " ").map(String.init)
            if let i = words.first.flatMap(Int.init), ChopDesign.samples.indices.contains(i) { index = i }
            if words.count > 1, let g = Int(words[1]).flatMap(ChopGrade.init) { DispatchQueue.main.async { grade = g } }
            if words.contains("face") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    stage.turnOver(true)
                }
            }
        }
    }
}
#endif
