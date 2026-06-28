import SwiftUI

struct ContentView: View {
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            VMNavigationContainer()
                .tabItem {
                    Label("虚拟机", systemImage: "rectangle.stack")
                }
                .tag(0)

            ImagesView()
                .tabItem {
                    Label("镜像", systemImage: "opticaldisc")
                }
                .tag(1)

            TemplatesView()
                .tabItem {
                    Label("模板", systemImage: "square.grid.2x2")
                }
                .tag(2)
        }
    }
}

#Preview {
    ContentView()
}
