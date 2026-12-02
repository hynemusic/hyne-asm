using System.Windows;
using System.Windows.Markup;
using System.Windows.Media;

namespace HyneAsm.App;

/// <summary>Slim, rounded scrollbars for every window of the app (instead of the classic Win32 ones): no arrow
/// buttons, a thin thumb in the theme's text colour that widens while the mouse is over the bar. The colours are
/// dynamic resources, so switching the theme re-colours open windows too.</summary>
static class ScrollStyle
{
    const string ThumbKey = "HmScrollThumb", ThumbHotKey = "HmScrollThumbHot";

    const string Xaml = """
        <ResourceDictionary xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
                            xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml">
          <Style x:Key="HmPageButton" TargetType="RepeatButton">
            <Setter Property="Focusable" Value="False"/>
            <Setter Property="IsTabStop" Value="False"/>
            <Setter Property="Template">
              <Setter.Value>
                <ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate>
              </Setter.Value>
            </Setter>
          </Style>
          <Style x:Key="HmThumb" TargetType="Thumb">
            <Setter Property="Template">
              <Setter.Value>
                <ControlTemplate TargetType="Thumb">
                  <Border x:Name="T" CornerRadius="3" Background="{DynamicResource HmScrollThumb}"/>
                  <ControlTemplate.Triggers>
                    <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="T" Property="Background" Value="{DynamicResource HmScrollThumbHot}"/></Trigger>
                    <Trigger Property="IsDragging" Value="True"><Setter TargetName="T" Property="Background" Value="{DynamicResource HmScrollThumbHot}"/></Trigger>
                  </ControlTemplate.Triggers>
                </ControlTemplate>
              </Setter.Value>
            </Setter>
          </Style>
          <Style TargetType="ScrollBar">
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Width" Value="10"/>
            <Setter Property="MinWidth" Value="10"/>
            <Setter Property="Template">
              <Setter.Value>
                <ControlTemplate TargetType="ScrollBar">
                  <Grid Background="Transparent" SnapsToDevicePixels="True">
                    <Track x:Name="PART_Track" IsDirectionReversed="True" Margin="3,2,3,2">
                      <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource HmPageButton}" Command="ScrollBar.PageUpCommand"/></Track.DecreaseRepeatButton>
                      <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource HmPageButton}" Command="ScrollBar.PageDownCommand"/></Track.IncreaseRepeatButton>
                      <Track.Thumb><Thumb Style="{StaticResource HmThumb}" MinHeight="24"/></Track.Thumb>
                    </Track>
                  </Grid>
                  <ControlTemplate.Triggers>
                    <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="PART_Track" Property="Margin" Value="1,2,1,2"/></Trigger>
                  </ControlTemplate.Triggers>
                </ControlTemplate>
              </Setter.Value>
            </Setter>
            <Style.Triggers>
              <Trigger Property="Orientation" Value="Horizontal">
                <Setter Property="Width" Value="Auto"/>
                <Setter Property="MinWidth" Value="0"/>
                <Setter Property="Height" Value="10"/>
                <Setter Property="MinHeight" Value="10"/>
                <Setter Property="Template">
                  <Setter.Value>
                    <ControlTemplate TargetType="ScrollBar">
                      <Grid Background="Transparent" SnapsToDevicePixels="True">
                        <Track x:Name="PART_Track" IsDirectionReversed="False" Margin="2,3,2,3">
                          <Track.DecreaseRepeatButton><RepeatButton Style="{StaticResource HmPageButton}" Command="ScrollBar.PageLeftCommand"/></Track.DecreaseRepeatButton>
                          <Track.IncreaseRepeatButton><RepeatButton Style="{StaticResource HmPageButton}" Command="ScrollBar.PageRightCommand"/></Track.IncreaseRepeatButton>
                          <Track.Thumb><Thumb Style="{StaticResource HmThumb}" MinWidth="24"/></Track.Thumb>
                        </Track>
                      </Grid>
                      <ControlTemplate.Triggers>
                        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="PART_Track" Property="Margin" Value="2,1,2,1"/></Trigger>
                      </ControlTemplate.Triggers>
                    </ControlTemplate>
                  </Setter.Value>
                </Setter>
              </Trigger>
            </Style.Triggers>
          </Style>
        </ResourceDictionary>
        """;

    public static void Install(Application app)
    {
        app.Resources.MergedDictionaries.Add((ResourceDictionary)XamlReader.Parse(Xaml));
        Recolor();
    }

    /// <summary>Called after every theme switch.</summary>
    public static void Recolor()
    {
        if (Application.Current is not { } app) return;
        var t = Theme.Current.TextPrimary;
        app.Resources[ThumbKey] = Theme.B(Color.FromArgb(Theme.Current.IsDark ? (byte)0x55 : (byte)0x60, t.R, t.G, t.B));
        app.Resources[ThumbHotKey] = Theme.B(Color.FromArgb(Theme.Current.IsDark ? (byte)0x99 : (byte)0xA0, t.R, t.G, t.B));
    }
}
