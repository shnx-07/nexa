#include "nexa_picker.hpp"

#include <QCache>
#include <QImageReader>
#include <QMutex>
#include <QMutexLocker>
#include <QPointer>
#include <QSGFlatColorMaterial>
#include <QSGGeometry>
#include <QSGGeometryNode>
#include <QSGNode>
#include <QSGTexture>
#include <QSGTextureMaterial>
#include <QQuickWindow>
#include <QtConcurrent/QtConcurrent>
#include <QtMath>

namespace {

QString toLocalFilePath(const QString &src) {
    if (src.isEmpty())
        return {};
    if (src.startsWith(QLatin1String("file://"))) {
        return QUrl(src).toLocalFile();
    }
    return src;
}

QCache<QString, QImage> &imageCache() {
    static QCache<QString, QImage> cache(180);
    return cache;
}

QMutex &imageCacheMutex() {
    static QMutex mtx;
    return mtx;
}

QImage loadScaledImage(const QString &src, int targetW, int targetH) {
    const QString path = toLocalFilePath(src);
    if (path.isEmpty())
        return {};

    const QString key = path + QLatin1Char('@') + QString::number(targetW) + QLatin1Char('x') + QString::number(targetH);
    {
        QMutexLocker lock(&imageCacheMutex());
        if (const QImage *cached = imageCache().object(key)) {
            return *cached;
        }
    }

    QImageReader reader(path);
    reader.setAutoTransform(true);
    const QSize orig = reader.size();
    if (orig.isValid() && targetW > 0 && targetH > 0) {
        const QSize scaled = orig.scaled(targetW, targetH, Qt::KeepAspectRatioByExpanding);
        reader.setScaledSize(scaled);
    }
    QImage img = reader.read();
    if (img.isNull())
        return {};
    if (img.format() != QImage::Format_RGBA8888_Premultiplied)
        img = img.convertToFormat(QImage::Format_RGBA8888_Premultiplied);

    {
        QMutexLocker lock(&imageCacheMutex());
        imageCache().insert(key, new QImage(img));
    }
    return img;
}

void computeAspectCropUV(const QSize &imgSize, qreal boxW, qreal boxH,
                         float &u0, float &v0, float &u1, float &v1) {
    u0 = 0.0f; v0 = 0.0f; u1 = 1.0f; v1 = 1.0f;
    if (!imgSize.isValid() || imgSize.width() <= 0 || imgSize.height() <= 0 || boxW <= 0 || boxH <= 0)
        return;
    const qreal imgAspect = qreal(imgSize.width()) / qreal(imgSize.height());
    const qreal boxAspect = boxW / boxH;
    if (imgAspect > boxAspect) {
        const float span = float(boxAspect / imgAspect);
        u0 = (1.0f - span) * 0.5f;
        u1 = u0 + span;
    } else if (imgAspect < boxAspect) {
        const float span = float(imgAspect / boxAspect);
        v0 = (1.0f - span) * 0.5f;
        v1 = v0 + span;
    }
}

struct TexCardNode : public QSGGeometryNode {
    QSGTextureMaterial texMat;
    QSGFlatColorMaterial fallbackMat;
    QSGTexture *ownedTex = nullptr;
    QSGGeometryNode *borderNode = nullptr;
    QSGFlatColorMaterial borderMat;

    ~TexCardNode() override { delete ownedTex; }
};

} // namespace

// ============================================================================
// NexaHexTile
// ============================================================================

NexaHexTile::NexaHexTile(QQuickItem *parent) : QQuickItem(parent) {
    setFlag(ItemHasContents, true);
}

void NexaHexTile::setSource(const QString &src) {
    if (m_source == src) return;
    m_source = src;
    emit sourceChanged();
    startLoad();
}

void NexaHexTile::setBorderColor(const QColor &c) {
    if (m_borderColor == c) return;
    m_borderColor = c;
    emit borderColorChanged();
    update();
}

void NexaHexTile::setBorderWidth(qreal w) {
    if (qFuzzyCompare(m_borderWidth, w)) return;
    m_borderWidth = w;
    emit borderWidthChanged();
    update();
}

void NexaHexTile::setDecodeWidth(int w) {
    if (m_decodeW == w) return;
    m_decodeW = w;
    emit decodeWidthChanged();
}

void NexaHexTile::setDecodeHeight(int h) {
    if (m_decodeH == h) return;
    m_decodeH = h;
    emit decodeHeightChanged();
}

void NexaHexTile::startLoad() {
    const quint64 gen = ++m_loadGen;
    const QString src = m_source;
    const int dw = m_decodeW;
    const int dh = m_decodeH;
    QPointer<NexaHexTile> self(this);

    (void)QtConcurrent::run([self, gen, src, dw, dh]() {
        QImage img = loadScaledImage(src, dw, dh);
        if (!self) return;
        QMetaObject::invokeMethod(self, [self, gen, img = std::move(img)]() mutable {
            if (!self || self->m_loadGen != gen) return;
            self->m_image = std::move(img);
            self->m_imageDirty = true;
            self->update();
        }, Qt::QueuedConnection);
    });
}

QSGNode *NexaHexTile::updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *) {
    auto *node = static_cast<TexCardNode *>(oldNode);
    const float w = float(width());
    const float h = float(height());
    if (w <= 1.0f || h <= 1.0f) {
        delete node;
        return nullptr;
    }

    if (!node) {
        node = new TexCardNode();
        auto *geom = new QSGGeometry(QSGGeometry::defaultAttributes_TexturedPoint2D(), 8);
        geom->setDrawingMode(QSGGeometry::DrawTriangleFan);
        node->setGeometry(geom);
        node->setFlag(QSGNode::OwnsGeometry);

        node->fallbackMat.setColor(QColor(24, 24, 28));
        node->setMaterial(&node->fallbackMat);

        node->borderNode = new QSGGeometryNode();
        auto *bGeom = new QSGGeometry(QSGGeometry::defaultAttributes_Point2D(), 7);
        bGeom->setDrawingMode(QSGGeometry::DrawLineStrip);
        bGeom->setLineWidth(2.0f);
        node->borderNode->setGeometry(bGeom);
        node->borderNode->setFlag(QSGNode::OwnsGeometry);
        node->borderNode->setMaterial(&node->borderMat);
        node->appendChildNode(node->borderNode);
    }

    if (m_imageDirty && window()) {
        m_imageDirty = false;
        delete node->ownedTex;
        node->ownedTex = nullptr;
        if (!m_image.isNull()) {
            node->ownedTex = window()->createTextureFromImage(m_image);
            if (node->ownedTex) {
                node->ownedTex->setFiltering(QSGTexture::Linear);
                node->texMat.setTexture(node->ownedTex);
                node->setMaterial(&node->texMat);
                node->markDirty(QSGNode::DirtyMaterial);
            }
        } else {
            node->setMaterial(&node->fallbackMat);
            node->markDirty(QSGNode::DirtyMaterial);
        }
    }

    float u0, v0, u1, v1;
    computeAspectCropUV(m_image.size(), w, h, u0, v0, u1, v1);
    const float du = u1 - u0;
    const float dv = v1 - v0;

    // Flat-top hexagon vertices (normalized [0..1])
    const float px[6] = {0.25f, 0.75f, 1.0f, 0.75f, 0.25f, 0.0f};
    const float py[6] = {0.0f,  0.0f,  0.5f, 1.0f,  1.0f,  0.5f};

    auto *verts = node->geometry()->vertexDataAsTexturedPoint2D();
    verts[0].set(w * 0.5f, h * 0.5f, u0 + du * 0.5f, v0 + dv * 0.5f);
    for (int i = 0; i < 6; ++i) {
        verts[i + 1].set(w * px[i], h * py[i], u0 + du * px[i], v0 + dv * py[i]);
    }
    verts[7].set(w * px[0], h * py[0], u0 + du * px[0], v0 + dv * py[0]);
    node->markDirty(QSGNode::DirtyGeometry);

    // Border strip
    auto *bGeom = node->borderNode->geometry();
    bGeom->setLineWidth(float(qMax(1.0, m_borderWidth)));
    auto *bVerts = bGeom->vertexDataAsPoint2D();
    for (int i = 0; i < 6; ++i) {
        bVerts[i].set(w * px[i], h * py[i]);
    }
    bVerts[6].set(w * px[0], h * py[0]);
    node->borderMat.setColor(m_borderWidth > 0.0 ? m_borderColor : QColor(Qt::transparent));
    node->borderNode->markDirty(QSGNode::DirtyGeometry | QSGNode::DirtyMaterial);

    return node;
}

// ============================================================================
// NexaPerspectiveCard
// ============================================================================

NexaPerspectiveCard::NexaPerspectiveCard(QQuickItem *parent) : QQuickItem(parent) {
    setFlag(ItemHasContents, true);
}

void NexaPerspectiveCard::setSource(const QString &src) {
    if (m_source == src) return;
    m_source = src;
    emit sourceChanged();
    startLoad();
}

void NexaPerspectiveCard::setTopScale(qreal v) {
    if (qFuzzyCompare(m_topScale, v)) return;
    m_topScale = v;
    emit geometryPropChanged();
    update();
}

void NexaPerspectiveCard::setBottomScale(qreal v) {
    if (qFuzzyCompare(m_bottomScale, v)) return;
    m_bottomScale = v;
    emit geometryPropChanged();
    update();
}

void NexaPerspectiveCard::setSkewX(qreal v) {
    if (qFuzzyCompare(m_skewX, v)) return;
    m_skewX = v;
    emit geometryPropChanged();
    update();
}

void NexaPerspectiveCard::setCornerRadius(qreal v) {
    if (qFuzzyCompare(m_cornerRadius, v)) return;
    m_cornerRadius = v;
    emit geometryPropChanged();
    update();
}

void NexaPerspectiveCard::setBorderColor(const QColor &c) {
    if (m_borderColor == c) return;
    m_borderColor = c;
    emit borderChanged();
    update();
}

void NexaPerspectiveCard::setBorderWidth(qreal w) {
    if (qFuzzyCompare(m_borderWidth, w)) return;
    m_borderWidth = w;
    emit borderChanged();
    update();
}

void NexaPerspectiveCard::setDecodeWidth(int w) {
    if (m_decodeW == w) return;
    m_decodeW = w;
    emit decodeWidthChanged();
}

void NexaPerspectiveCard::setDecodeHeight(int h) {
    if (m_decodeH == h) return;
    m_decodeH = h;
    emit decodeHeightChanged();
}

void NexaPerspectiveCard::startLoad() {
    const quint64 gen = ++m_loadGen;
    const QString src = m_source;
    const int dw = m_decodeW;
    const int dh = m_decodeH;
    QPointer<NexaPerspectiveCard> self(this);

    (void)QtConcurrent::run([self, gen, src, dw, dh]() {
        QImage img = loadScaledImage(src, dw, dh);
        if (!self) return;
        QMetaObject::invokeMethod(self, [self, gen, img = std::move(img)]() mutable {
            if (!self || self->m_loadGen != gen) return;
            self->m_image = std::move(img);
            self->m_imageDirty = true;
            self->update();
        }, Qt::QueuedConnection);
    });
}

QSGNode *NexaPerspectiveCard::updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *) {
    auto *node = static_cast<TexCardNode *>(oldNode);
    const float w = float(width());
    const float h = float(height());
    if (w <= 1.0f || h <= 1.0f) {
        delete node;
        return nullptr;
    }

    if (!node) {
        node = new TexCardNode();
        auto *geom = new QSGGeometry(QSGGeometry::defaultAttributes_TexturedPoint2D(), 4);
        geom->setDrawingMode(QSGGeometry::DrawTriangleStrip);
        node->setGeometry(geom);
        node->setFlag(QSGNode::OwnsGeometry);

        node->fallbackMat.setColor(QColor(24, 24, 28));
        node->setMaterial(&node->fallbackMat);

        node->borderNode = new QSGGeometryNode();
        auto *bGeom = new QSGGeometry(QSGGeometry::defaultAttributes_Point2D(), 5);
        bGeom->setDrawingMode(QSGGeometry::DrawLineStrip);
        bGeom->setLineWidth(1.5f);
        node->borderNode->setGeometry(bGeom);
        node->borderNode->setFlag(QSGNode::OwnsGeometry);
        node->borderNode->setMaterial(&node->borderMat);
        node->appendChildNode(node->borderNode);
    }

    if (m_imageDirty && window()) {
        m_imageDirty = false;
        delete node->ownedTex;
        node->ownedTex = nullptr;
        if (!m_image.isNull()) {
            node->ownedTex = window()->createTextureFromImage(m_image);
            if (node->ownedTex) {
                node->ownedTex->setFiltering(QSGTexture::Linear);
                node->texMat.setTexture(node->ownedTex);
                node->setMaterial(&node->texMat);
                node->markDirty(QSGNode::DirtyMaterial);
            }
        } else {
            node->setMaterial(&node->fallbackMat);
            node->markDirty(QSGNode::DirtyMaterial);
        }
    }

    float u0, v0, u1, v1;
    computeAspectCropUV(m_image.size(), w, h, u0, v0, u1, v1);

    const float topInset = w * (1.0f - float(m_topScale)) * 0.5f;
    const float botInset = w * (1.0f - float(m_bottomScale)) * 0.5f;
    const float skewPx = h * float(m_skewX) * 0.5f;

    const float tlX = topInset - skewPx;
    const float trX = w - topInset - skewPx;
    const float blX = botInset + skewPx;
    const float brX = w - botInset + skewPx;

    auto *verts = node->geometry()->vertexDataAsTexturedPoint2D();
    verts[0].set(tlX, 0.0f, u0, v0);
    verts[1].set(blX, h,    u0, v1);
    verts[2].set(trX, 0.0f, u1, v0);
    verts[3].set(brX, h,    u1, v1);
    node->markDirty(QSGNode::DirtyGeometry);

    auto *bGeom = node->borderNode->geometry();
    bGeom->setLineWidth(float(qMax(1.0, m_borderWidth)));
    auto *bVerts = bGeom->vertexDataAsPoint2D();
    bVerts[0].set(tlX, 0.0f);
    bVerts[1].set(trX, 0.0f);
    bVerts[2].set(brX, h);
    bVerts[3].set(blX, h);
    bVerts[4].set(tlX, 0.0f);
    node->borderMat.setColor(m_borderWidth > 0.0 ? m_borderColor : QColor(Qt::transparent));
    node->borderNode->markDirty(QSGNode::DirtyGeometry | QSGNode::DirtyMaterial);

    return node;
}
