// Ported verbatim from Author (visionOS) — Third Party/NodeImmersiveView.
// Keep in step with Author; only the platform guard is ours.
#if os(visionOS)
//
// NodeImmersiveView.swift
//

import SwiftUI
import RealityKit

// MARK: -

public protocol ItemProtocol: Hashable, Identifiable {

    // MARK: -

    var isAttachmentsEnabled: Bool { get }

    var position: SIMD3<Float>? { get set }

    /// True when both values render the same node image, ignoring state the
    /// canvas can apply in place (like position). Gates the expensive
    /// rasterize-and-rebuild path when a node changes.
    func isVisuallyEqual(to other: Self) -> Bool
}

// MARK: -

public extension ItemProtocol {

    // MARK: -

    func isVisuallyEqual(to other: Self) -> Bool {
        return self == other
    }
}

// MARK: -

public struct AnchorRule {
    
    // MARK: -
    
    public static var empty: AnchorRule {
        return AnchorRule(
            anchor: .zero,
            offset: .zero
        )
    }
    
    // MARK: -
    
    public var anchor: SIMD3<Float>
    public var offset: SIMD3<Float>
}

// MARK: -

public struct NodeImmersiveView<
    Items: RandomAccessCollection,
    C: View,
    A: View
>: View where Items.Element: ItemProtocol {
    
    // MARK: -
    
    let items: Items
    
    let connectionsCount: Int
    
    let constructorViewBlock: ConstructorViewBlock
    
    let constructorAttachmentBlock: ConstructorAttachmentBlock
    
    let constructorNodeModelEntityBlock: ConstructorNodeModelEntityBlock
    
    // MARK: -
    
    @State var content: RealityViewContent?
    
    @State var attachments: RealityViewAttachments?
    
    // MARK: -
    
    @State var magnification: CGFloat = 1.0
    
    @State var hasPinchIn = false
    @State var hasPinchOut = false
    
    // MARK: -
    
    var constructorConnectionModelEntityBlock: ConstructorConnectionModelEntityBlock?
    
    var attachmentIdentifiersBlock: AttachmentIdentifiersBlock?
    
    var attachmentAnchorRuleBlock: AttachmentAnchorRuleBlock?
    
    var shouldEnableNodeBlock: ShouldEnableNodeBlock?
    
    var shouldMoveNodeBlock: ShouldMoveNodeBlock?
    
    var shouldCheckMoveAnotherNodesBlock: ShouldCheckMoveAnotherNodesBlock?
    
    var shouldMoveAnotherNodeBlock: ShouldMoveAnotherNodeBlock?
    
    var shouldDrawConnectionForNodeBlock: ShouldDrawConnectionForNodeBlock?
    
    var shouldUseHoverNodeBlock: ShouldUseHoverNodeBlock?
    
    var connectedNodesToNodeBlock: ConnectedNodesToNodeBlock?
    
    var nodeMaxWidthBlock: NodeMaxWidthBlock?

    /// Origami addition (carry back to Author): the caller draws each node
    /// itself (a live attachment) and wants only its size — so the node's
    /// view is measured, never rendered to an image nor uploaded as a
    /// texture. With hundreds of nodes that is hundreds of large textures
    /// a rebuild no longer makes and throws away.
    var measuresNodesOnly = false

    /// Origami addition (10 Dec 2026, carry back to Author): nodes whose
    /// measured size depends on nothing but a key — every Hyperbolic dot is
    /// one of two fixed faces — are measured once per key and that size
    /// reused, rather than each standing up a hosting controller of its own.
    /// nil, or a nil key: measured every time, as before.
    var nodeMeasureKeyBlock: ((Items.Element) -> AnyHashable?)?

    /// Origami addition (carry back to Author): which items need an
    /// attachment declared at all. Every item used to get one, most of
    /// them empty; nil keeps that.
    var needsAttachmentBlock: ((Items.Element) -> Bool)?
    
    var onMoveNodeBlock: OnMoveNodeBlock?
    
    var onEndMoveNodeBlock: OnEndMoveNodeBlock?
    
    var onTapNodeBlock: OnTapNodeBlock?
    
    var onLongTapNodeBlock: OnLongTapNodeBlock?
    
    var onPinchInBlock: OnPinchInBlock?
    
    var onPinchOutBlock: OnPinchOutBlock?

    var onUpdateNodeSizesBlock: OnUpdateNodeSizesBlock?

    // Origami addition (carry back to Author): constrains a dragged
    // node's position — (item, proposed, dragStart) → allowed.
    var constrainMovedNodeBlock: ConstrainMovedNodeBlock?

    /// Handed the RealityView content once, in the make closure, so a caller
    /// can add its own entities (e.g. the forearm arm menu).
    var onSetupContentBlock: ((RealityViewContent) -> Void)?

    /// Called first on a single tap; returning true means the caller handled
    /// the tapped entity (e.g. an arm-menu chip) and node handling is skipped.
    var onTapEntityBlock: ((Entity) -> Bool)?

    var defaultMaxWidth: CGFloat = 200.0
    
    var defaultNodePosition: SIMD3<Float> = [0.0, 1.0, -1.0]
    
    // MARK: -
    
    public init(
        _ items: Items,
        _ connectionsCount: Int,
        @ViewBuilder constructorView: @escaping ConstructorViewBlock,
        @ViewBuilder constructorAttachment: @escaping ConstructorAttachmentBlock,
        constructorNodeModelEntity: @escaping ConstructorNodeModelEntityBlock
    ) {
        self.items = items
        self.connectionsCount = connectionsCount
        self.constructorViewBlock = constructorView
        self.constructorAttachmentBlock = constructorAttachment
        self.constructorNodeModelEntityBlock = constructorNodeModelEntity
    }
    
    // MARK: -
    
    public var body: some View {
        RealityView { content, attachments in
            self.content = content
            self.attachments = attachments
            
            setupPinchArea()

            onSetupContentBlock?(content)

            update(content, attachments)
        } update: { content, attachments in
            update(content, attachments)
        } attachments: {
            ForEach(items.filter { needsAttachmentBlock?($0) ?? true }) { item in
                let identifiers = {
                    if let result = attachmentIdentifiersBlock?(item), !result.isEmpty {
                        return result
                    }
                    
                    return [item.id]
                }()
                
                ForEach(identifiers, id: \.self) { identifier in
                    Attachment(id: identifier) {
                        constructorAttachmentBlock(identifier, item)
                    }
                }
            }
        }
        // Origami change (15 Nov 2026, carry back to Author): the double tap
        // is asked first, and a single tap counts only once it is clear no
        // second is coming — as Author's LiquidSurface does. Attached one
        // after another, the single tap took every pinch, so a double pinch
        // arrived as two singles (select, then let go) and never opened.
        // (The triple tap answered nothing and is no longer attached.)
        .gesture(doubleTapGesture().exclusively(before: tapGesture()))
        .gesture(longTapGesture())
        .gesture(dragGesture())
        .gesture(pinchGesture())
        .onAppear {
            ShouldDrawConnectionComponent.registerComponent()
            ConnectedNodeComponent.registerComponent()
            MovableConnectionComponent.registerComponent()
            ExtentsComponent.registerComponent()
            NodeGlideTargetComponent.registerComponent()
            
            MovableConnectionsSystem.registerSystem()
        }
    }
}
#endif
