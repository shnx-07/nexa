#pragma once

#include <QColor>
#include <QImage>
#include <QQuickItem>
#include <QUrl>
#include <QtQml/qqmlregistration.h>

class NexaHexTile : public QQuickItem {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(QColor borderColor READ borderColor WRITE setBorderColor NOTIFY borderColorChanged)
    Q_PROPERTY(qreal borderWidth READ borderWidth WRITE setBorderWidth NOTIFY borderWidthChanged)
    Q_PROPERTY(int decodeWidth READ decodeWidth WRITE setDecodeWidth NOTIFY decodeWidthChanged)
    Q_PROPERTY(int decodeHeight READ decodeHeight WRITE setDecodeHeight NOTIFY decodeHeightChanged)

public:
    explicit NexaHexTile(QQuickItem *parent = nullptr);

    QString source() const { return m_source; }
    void setSource(const QString &src);

    QColor borderColor() const { return m_borderColor; }
    void setBorderColor(const QColor &c);

    qreal borderWidth() const { return m_borderWidth; }
    void setBorderWidth(qreal w);

    int decodeWidth() const { return m_decodeW; }
    void setDecodeWidth(int w);

    int decodeHeight() const { return m_decodeH; }
    void setDecodeHeight(int h);

signals:
    void sourceChanged();
    void borderColorChanged();
    void borderWidthChanged();
    void decodeWidthChanged();
    void decodeHeightChanged();

protected:
    QSGNode *updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *) override;

private:
    void startLoad();

    QString m_source;
    QColor m_borderColor{Qt::transparent};
    qreal m_borderWidth = 0.0;
    int m_decodeW = 320;
    int m_decodeH = 280;
    QImage m_image;
    bool m_imageDirty = false;
    quint64 m_loadGen = 0;
};

class NexaPerspectiveCard : public QQuickItem {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(qreal topScale READ topScale WRITE setTopScale NOTIFY geometryPropChanged)
    Q_PROPERTY(qreal bottomScale READ bottomScale WRITE setBottomScale NOTIFY geometryPropChanged)
    Q_PROPERTY(qreal skewX READ skewX WRITE setSkewX NOTIFY geometryPropChanged)
    Q_PROPERTY(qreal cornerRadius READ cornerRadius WRITE setCornerRadius NOTIFY geometryPropChanged)
    Q_PROPERTY(QColor borderColor READ borderColor WRITE setBorderColor NOTIFY borderChanged)
    Q_PROPERTY(qreal borderWidth READ borderWidth WRITE setBorderWidth NOTIFY borderChanged)
    Q_PROPERTY(int decodeWidth READ decodeWidth WRITE setDecodeWidth NOTIFY decodeWidthChanged)
    Q_PROPERTY(int decodeHeight READ decodeHeight WRITE setDecodeHeight NOTIFY decodeHeightChanged)

public:
    explicit NexaPerspectiveCard(QQuickItem *parent = nullptr);

    QString source() const { return m_source; }
    void setSource(const QString &src);

    qreal topScale() const { return m_topScale; }
    void setTopScale(qreal v);

    qreal bottomScale() const { return m_bottomScale; }
    void setBottomScale(qreal v);

    qreal skewX() const { return m_skewX; }
    void setSkewX(qreal v);

    qreal cornerRadius() const { return m_cornerRadius; }
    void setCornerRadius(qreal v);

    QColor borderColor() const { return m_borderColor; }
    void setBorderColor(const QColor &c);

    qreal borderWidth() const { return m_borderWidth; }
    void setBorderWidth(qreal w);

    int decodeWidth() const { return m_decodeW; }
    void setDecodeWidth(int w);

    int decodeHeight() const { return m_decodeH; }
    void setDecodeHeight(int h);

signals:
    void sourceChanged();
    void geometryPropChanged();
    void borderChanged();
    void decodeWidthChanged();
    void decodeHeightChanged();

protected:
    QSGNode *updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *) override;

private:
    void startLoad();

    QString m_source;
    qreal m_topScale = 1.0;
    qreal m_bottomScale = 1.0;
    qreal m_skewX = 0.0;
    qreal m_cornerRadius = 14.0;
    QColor m_borderColor{255, 255, 255, 40};
    qreal m_borderWidth = 1.0;
    int m_decodeW = 640;
    int m_decodeH = 420;
    QImage m_image;
    bool m_imageDirty = false;
    quint64 m_loadGen = 0;
};
