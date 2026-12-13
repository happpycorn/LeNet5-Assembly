using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

internal sealed class DigitPadApp
{
    private readonly Window window;
    private readonly DigitSurface pad = new DigitSurface();
    private readonly Image modelPreview;
    private readonly TextBlock prediction;
    private readonly TextBlock confidence;
    private readonly ProgressBar[] bars = new ProgressBar[10];
    private readonly TextBlock[] percentages = new TextBlock[10];
    private readonly InferenceWorker worker;
    private readonly DispatcherTimer timer;
    private bool dirty;
    private bool busy;
    private bool closed;
    private bool workerFailed;
    private int inputVersion;

    [STAThread]
    private static void Main()
    {
        var app = new Application();
        try
        {
            app.Run(new DigitPadApp().window);
        }
        catch (Exception error)
        {
            MessageBox.Show(error.Message, "無法啟動手寫數字辨識", MessageBoxButton.OK, MessageBoxImage.Error);
        }
    }

    private DigitPadApp()
    {
        using (var xaml = Assembly.GetExecutingAssembly().GetManifestResourceStream("DigitPad.xaml"))
            window = (Window)XamlReader.Load(xaml);

        ((Border)window.FindName("PadHost")).Child = pad;
        modelPreview = (Image)window.FindName("ModelPreview");
        prediction = (TextBlock)window.FindName("Prediction");
        confidence = (TextBlock)window.FindName("Confidence");
        AddProbabilityRows((Grid)window.FindName("ProbabilityRows"));
        worker = new InferenceWorker(AppDomain.CurrentDomain.BaseDirectory);

        ((Button)window.FindName("ClearButton")).Click += (sender, e) => Clear();
        window.PreviewKeyDown += (sender, e) =>
        {
            if (e.Key == Key.Escape)
            {
                Clear();
                e.Handled = true;
            }
        };
        pad.InkChanged += () =>
        {
            inputVersion++;
            dirty = true;
        };
        timer = new DispatcherTimer(DispatcherPriority.Background) { Interval = TimeSpan.FromMilliseconds(60) };
        timer.Tick += UpdatePrediction;
        window.Closed += (sender, e) =>
        {
            closed = true;
            timer.Stop();
            worker.Dispose();
        };
        timer.Start();
    }

    private void AddProbabilityRows(Grid rows)
    {
        rows.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(24) });
        rows.ColumnDefinitions.Add(new ColumnDefinition());
        rows.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(66) });

        for (int digit = 0; digit < bars.Length; digit++)
        {
            rows.RowDefinitions.Add(new RowDefinition());
            var label = new TextBlock { Text = digit.ToString(), VerticalAlignment = VerticalAlignment.Center };
            var bar = new ProgressBar { Maximum = 1, Style = (Style)window.FindResource("ProbabilityBar") };
            System.Windows.Automation.AutomationProperties.SetName(bar, digit + " 的機率");
            var percentage = new TextBlock
            {
                Text = "—", TextAlignment = TextAlignment.Right, VerticalAlignment = VerticalAlignment.Center,
                Foreground = (Brush)window.FindResource("Muted")
            };
            Grid.SetRow(label, digit);
            Grid.SetRow(bar, digit);
            Grid.SetRow(percentage, digit);
            Grid.SetColumn(bar, 1);
            Grid.SetColumn(percentage, 2);
            rows.Children.Add(label);
            rows.Children.Add(bar);
            rows.Children.Add(percentage);
            bars[digit] = bar;
            percentages[digit] = percentage;
        }
    }

    private void Clear()
    {
        inputVersion++;
        dirty = false;
        pad.Clear();
        modelPreview.Source = null;
        confidence.ToolTip = null;
        ShowProbabilities(null);
    }

    private async void UpdatePrediction(object sender, EventArgs e)
    {
        if (!dirty || busy || workerFailed)
            return;

        busy = true;
        dirty = false;
        int version = inputVersion;
        try
        {
            byte[] frame = pad.MakeModelFrame();
            modelPreview.Source = ModelInput.MakePreview(frame);
            double[] probabilities = await Task.Run(() => worker.Predict(frame));
            if (!closed && version == inputVersion)
                ShowProbabilities(probabilities);
        }
        catch (Exception error)
        {
            if (!closed)
            {
                workerFailed = true;
                ShowProbabilities(null);
                confidence.ToolTip = error.Message;
            }
        }
        finally
        {
            busy = false;
        }
    }

    private void ShowProbabilities(double[] probabilities)
    {
        int best = -1;
        if (probabilities != null)
        {
            best = 0;
            for (int digit = 1; digit < probabilities.Length; digit++)
                if (probabilities[digit] > probabilities[best])
                    best = digit;
        }

        for (int digit = 0; digit < bars.Length; digit++)
        {
            bars[digit].Value = probabilities == null ? 0 : probabilities[digit];
            percentages[digit].Text = probabilities == null ? "—" : Percent(probabilities[digit]);
            percentages[digit].FontWeight = digit == best ? FontWeights.Bold : FontWeights.Normal;
            if (digit == best)
                bars[digit].Foreground = Brushes.Black;
            else
                bars[digit].ClearValue(Control.ForegroundProperty);
        }

        prediction.Text = best < 0 ? "—" : best.ToString();
        confidence.Text = workerFailed ? "推論中斷，請重新開啟視窗" :
            best < 0 ? "" : Percent(probabilities[best]);
    }

    private static string Percent(double value)
    {
        return (value * 100).ToString("0.0") + "%";
    }
}

internal static class ModelInput
{
    internal const int Side = 28;
    internal const int Padding = 2;
    internal const int PaddedSide = Side + 2 * Padding;
    internal const int FrameBytes = PaddedSide * PaddedSide * sizeof(float);

    internal static BitmapSource MakePreview(byte[] frame)
    {
        // Show the 28x28 input area without the two-pixel border used by LeNet.
        var pixels = new byte[Side * Side];
        for (int y = 0; y < Side; y++)
        {
            for (int x = 0; x < Side; x++)
            {
                int index = (y + Padding) * PaddedSide + x + Padding;
                float ink = BitConverter.ToSingle(frame, index * sizeof(float));
                pixels[y * Side + x] = (byte)Math.Round((1.0 - ink) * 255);
            }
        }
        return BitmapSource.Create(Side, Side, 96, 96, PixelFormats.Gray8, null, pixels, Side);
    }
}

internal sealed class DigitSurface : FrameworkElement
{
    private const double PenWidth = 17;
    private const int DigitSize = 20;
    private static readonly Brush InkBrush = Brushes.Black;
    private static readonly Pen InkPen = new Pen(InkBrush, PenWidth)
    {
        StartLineCap = PenLineCap.Round, EndLineCap = PenLineCap.Round
    };
    private readonly DrawingGroup ink = new DrawingGroup();
    private Point? lastPoint;

    internal event Action InkChanged;

    internal DigitSurface()
    {
        Cursor = Cursors.Cross;
        ClipToBounds = true;
        RenderOptions.SetBitmapScalingMode(this, BitmapScalingMode.NearestNeighbor);
    }

    protected override void OnRender(DrawingContext context)
    {
        var surface = new Rect(RenderSize);
        context.DrawRectangle(Brushes.White, null, surface);
        if (ink.Children.Count == 0 || surface.Width == 0 || surface.Height == 0)
            return;

        const int side = ModelInput.Side;
        context.DrawImage(RasterizeInk(surface, new Rect(0, 0, side, side), side), surface);
    }

    protected override void OnMouseLeftButtonDown(MouseButtonEventArgs e)
    {
        if (CaptureMouse())
        {
            AddPoint(e.GetPosition(this));
            e.Handled = true;
        }
    }

    protected override void OnMouseMove(MouseEventArgs e)
    {
        if (IsMouseCaptured && e.LeftButton == MouseButtonState.Pressed)
            AddPoint(e.GetPosition(this));
    }

    protected override void OnMouseLeftButtonUp(MouseButtonEventArgs e)
    {
        if (IsMouseCaptured)
        {
            AddPoint(e.GetPosition(this));
            ReleaseMouseCapture();
            e.Handled = true;
        }
    }

    protected override void OnLostMouseCapture(MouseEventArgs e)
    {
        lastPoint = null;
        base.OnLostMouseCapture(e);
    }

    private void AddPoint(Point position)
    {
        var point = new Point(Math.Max(0, Math.Min(ActualWidth, position.X)),
                              Math.Max(0, Math.Min(ActualHeight, position.Y)));
        if (point == lastPoint)
            return;

        using (DrawingContext context = ink.Append())
        {
            if (lastPoint.HasValue)
                context.DrawLine(InkPen, lastPoint.Value, point);
            else
                context.DrawEllipse(InkBrush, null, point, PenWidth / 2, PenWidth / 2);
        }
        lastPoint = point;
        InvalidateVisual();
        InkChanged();
    }

    internal void Clear()
    {
        ReleaseMouseCapture();
        lastPoint = null;
        ink.Children.Clear();
        InvalidateVisual();
    }

    internal byte[] MakeModelFrame()
    {
        // Retain the stroke aspect ratio in a 20x20 box using antialiased coverage.
        Rect bounds = Rect.Intersect(ink.Bounds, new Rect(RenderSize));
        double scale = DigitSize / Math.Max(bounds.Width, bounds.Height);
        double marginX = (DigitSize - bounds.Width * scale) / 2;
        double marginY = (DigitSize - bounds.Height * scale) / 2;
        var target = new Rect(marginX, marginY, bounds.Width * scale, bounds.Height * scale);
        var raster = RasterizeInk(bounds, target, DigitSize);
        var pixels = new byte[DigitSize * DigitSize * 4];
        raster.CopyPixels(pixels, DigitSize * 4, 0);

        int mass = 0;
        int weightedX = 0;
        int weightedY = 0;
        for (int y = 0; y < DigitSize; y++)
        {
            for (int x = 0; x < DigitSize; x++)
            {
                int opacity = pixels[(y * DigitSize + x) * 4 + 3];
                mass += opacity;
                weightedX += x * opacity;
                weightedY += y * opacity;
            }
        }

        // Center the ink by its mass and retain the model's two-pixel border.
        const int modelSize = ModelInput.PaddedSide;
        int left = ModelOffset(weightedX, mass);
        int top = ModelOffset(weightedY, mass);
        var image = new float[modelSize * modelSize];
        for (int y = 0; y < DigitSize; y++)
            for (int x = 0; x < DigitSize; x++)
                image[(top + y) * modelSize + left + x] = pixels[(y * DigitSize + x) * 4 + 3] / 255f;

        var frame = new byte[ModelInput.FrameBytes];
        Buffer.BlockCopy(image, 0, frame, 0, frame.Length);
        return frame;
    }

    private RenderTargetBitmap RasterizeInk(Rect source, Rect target, int size)
    {
        double scaleX = target.Width / source.Width;
        double scaleY = target.Height / source.Height;
        var visual = new DrawingVisual();
        using (DrawingContext context = visual.RenderOpen())
        {
            context.PushTransform(new MatrixTransform(scaleX, 0, 0, scaleY,
                target.X - source.X * scaleX, target.Y - source.Y * scaleY));
            context.PushClip(new RectangleGeometry(source));
            context.DrawDrawing(ink);
            context.Pop();
            context.Pop();
        }
        var bitmap = new RenderTargetBitmap(size, size, 96, 96, PixelFormats.Pbgra32);
        bitmap.Render(visual);
        return bitmap;
    }

    private static int ModelOffset(int weighted, int mass)
    {
        int target = (int)Math.Round((ModelInput.PaddedSide - 1) / 2.0 - (double)weighted / mass);
        return Math.Max(ModelInput.Padding, Math.Min(ModelInput.Side - DigitSize + ModelInput.Padding, target));
    }
}

internal sealed class InferenceWorker : IDisposable
{
    private readonly Process process;
    private readonly Stream input;
    private readonly Stream output;

    internal InferenceWorker(string directory)
    {
        string workerPath = Path.GetFullPath(Path.Combine(directory, "..", "Demo", "2-Recognize.exe"));
        string weightsPath = Path.Combine(directory, "..", "data", "weights.bin");
        if (!File.Exists(workerPath) || !File.Exists(weightsPath))
            throw new FileNotFoundException("請確認 Demo 裡有 2-Recognize.exe，並且 data 裡有 weights.bin。");

        var startInfo = new ProcessStartInfo(workerPath)
        {
            WorkingDirectory = directory, UseShellExecute = false, CreateNoWindow = true,
            RedirectStandardInput = true, RedirectStandardOutput = true
        };
        startInfo.EnvironmentVariables["LENET_GUI_WORKER"] = "1";
        process = Process.Start(startInfo);
        input = process.StandardInput.BaseStream;
        output = process.StandardOutput.BaseStream;
    }

    internal double[] Predict(byte[] frame)
    {
        input.Write(frame, 0, frame.Length);
        input.Flush();

        var reply = new byte[10 * sizeof(float)];
        int received = 0;
        while (received < reply.Length)
        {
            int count = output.Read(reply, received, reply.Length - received);
            if (count == 0)
                throw new EndOfStreamException("MASM 推論程式已結束，請確認 weights.bin 是有效的模型權重。");
            received += count;
        }

        var probabilities = new double[10];
        double max = double.NegativeInfinity;
        for (int digit = 0; digit < probabilities.Length; digit++)
        {
            double score = BitConverter.ToSingle(reply, digit * sizeof(float));
            if (double.IsNaN(score) || double.IsInfinity(score))
                throw new InvalidDataException("模型輸出了無效的分數。");
            probabilities[digit] = score;
            max = Math.Max(max, score);
        }

        double sum = 0;
        for (int digit = 0; digit < probabilities.Length; digit++)
        {
            probabilities[digit] = Math.Exp(probabilities[digit] - max);
            sum += probabilities[digit];
        }
        for (int digit = 0; digit < probabilities.Length; digit++)
            probabilities[digit] /= sum;
        return probabilities;
    }

    public void Dispose()
    {
        try
        {
            if (!process.HasExited)
                process.Kill();
        }
        catch (InvalidOperationException) { }
        catch (Win32Exception) { }
        input.Dispose();
        output.Dispose();
        process.Dispose();
    }
}
