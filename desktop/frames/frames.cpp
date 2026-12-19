// SPDX-License-Identifier: GPL-3.0-or-later
#include <QTimer>
#include <kwin/core/backendoutput.h>
#include <kwin/core/outputbackend.h>
#include <kwin/core/renderloop.h>
#include <kwin/main.h>
#include <kwin/plugin.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

using namespace std::chrono;
using namespace KWin;

// No periodic repaints. Measure from a repaint request until the next
// presentation. Coalesced or dropped requests deliberately share one
// outstanding timestamp.
class Frames final : public Plugin {
  int fd = -1;
  sockaddr_un address{};
  qint64 peak = -1;
  QTimer flush;
  void watch(BackendOutput *output) {
    RenderLoop *loop = output->renderLoop();
    if (!loop)
      return;
    auto start = std::make_shared<nanoseconds>(0);
    connect(loop, &RenderLoop::frameRequested, this, [start] {
      if (!start->count())
        *start =
            duration_cast<nanoseconds>(steady_clock::now().time_since_epoch());
    });
    connect(loop, &RenderLoop::framePresented, this,
            [this, start](RenderLoop *, nanoseconds t, PresentationMode) {
              if (start->count() && t >= *start) {
                peak = std::max<qint64>(
                    peak, duration_cast<milliseconds>(t - *start).count());
                *start = nanoseconds(0);
              }
            });
  }

public:
  Frames() {
    const auto runtime = qgetenv("XDG_RUNTIME_DIR");
    const auto path = runtime + "/aftertrace-frames";
    if (runtime.isEmpty() || path.size() >= qsizetype(sizeof(address.sun_path)))
      return;
    address.sun_family = AF_UNIX;
    memcpy(address.sun_path, path.constData(), path.size() + 1);
    fd = socket(AF_UNIX, SOCK_DGRAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
    if (fd < 0)
      return;
    auto backend = kwinApp()->outputBackend();
    for (auto o : backend->outputs())
      watch(o);
    connect(backend, &OutputBackend::outputAdded, this, &Frames::watch);
    connect(&flush, &QTimer::timeout, this, [this] {
      if (peak < 0)
        return;
      auto data = QByteArray::number(peak);
      sendto(fd, data.constData(), data.size(), MSG_DONTWAIT | MSG_NOSIGNAL,
             reinterpret_cast<sockaddr *>(&address), sizeof(address));
      peak = -1;
    });
    flush.start(2000);
  }
  ~Frames() override {
    if (fd >= 0)
      close(fd);
  }
};
class Factory final : public PluginFactory {
  Q_OBJECT
  Q_PLUGIN_METADATA(IID PluginFactory_iid FILE "metadata.json")
  Q_INTERFACES(KWin::PluginFactory)
public:
  std::unique_ptr<Plugin> create() const override {
    return std::make_unique<Frames>();
  }
};
#include "frames.moc"
