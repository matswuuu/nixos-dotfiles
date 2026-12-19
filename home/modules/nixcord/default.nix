{
  # Two clients side by side, each with its own plugins:
  # - Vesktop (primary): Electron + Vencord, config.plugins/userPlugins, cutefox theme.
  # - Discord Phoenix: native client + Equicord-2, config.plugins.equicordPhoenix.
  #   Phoenix doesn't load Vencord user plugins or Electron CSS themes.
  programs.nixcord = {
    enable = true;
    discord.phoenix = {
      enable = true;
      clientMod = "equicord";
    };

    config.plugins.equicordPhoenix = {
      betterGifAltText.enable = true;
      betterRoleContext.enable = true;
      biggerStreamPreview.enable = true;
      callTimer.enable = true;
      copyUserUrls.enable = true;
      crashHandler.enable = true;
      customRpc.enable = true;
      experiments.enable = true;
      expressionManager.enable = true;
      fakeNitro.enable = true;
      fakeProfileThemes.enable = true;
      favoriteEmojiFirst.enable = true;
      forceOwnerCrown.enable = true;
      fullSearchContext.enable = true;
      iLoveSpam.enable = true;
      imageFilename.enable = true;
      memberCount.enable = true;
      messageLatency.enable = true;
      messageLogger = {
        enable = true;
        ignoreBots = false;
      };
      newGuildSettings.enable = true;
      noDevtoolsWarning.enable = true;
      noF1.enable = true;
      noTypingAnimation.enable = true;
      noUnblockToJump.enable = true;
      permissionFreeWill.enable = true;
      permissionsViewer.enable = true;
      petPet.enable = true; # was petpet
      platformIndicators.enable = true;
      replyTimestamp.enable = true;
      roleColorEverywhere.enable = true;
      sendTimestamps.enable = true;
      serverInfo.enable = true;
      # Phoenix's ShowMeYourName has no mode/friendNicknames/displayNames keys;
      # the name format is picked in-app. inReplies -> replies.
      showMeYourName = {
        enable = true;
        replies = true;
        # Stand-in for the noDisplayNameStyles user plugin: plain font and
        # color for the secondary names.
        ignoreFonts = true;
        ignoreEffects = true;
      };
      showHiddenChannels.enable = true;
      showHiddenThings.enable = true;
      showTimeoutDuration.enable = true;
      silentTyping.enable = true;
      validReply.enable = true;
      validUser.enable = true;
      whoReacted.enable = true;

      # Alternatives to the Vencord user plugins, which Phoenix can't load:
      # removeChildishChannelNames -> cleanChannelName
      cleanChannelName.enable = true;
      # collapseChannelList -> collapsibleUi (native collapsible channel list)
      collapsibleUi.enable = true;

      # Always on in Equicord-2: noTrack, settings, equicordHelper (was
      # supportHelper). No Phoenix equivalent: concatenatedComponentExtractor,
      # disableDeepLinks, linuxScratch. Not needed outside Vesktop:
      # webContextMenus, webKeybinds, webScreenShareFixes.
    };

    # Primary client: Vesktop (Electron) with Vencord, plugins and user plugins.
    vesktop.enable = true;

    config = {
      frameless = true;

      plugins = {
        betterGifAltText.enable = true;
        betterRoleContext.enable = true;
        callTimer.enable = true;
        concatenatedComponentExtractor.enable = true;
        copyUserUrls.enable = true;
        crashHandler.enable = true;
        customRpc.enable = true;
        disableDeepLinks.enable = true;
        experiments.enable = true;
        expressionManager.enable = true;
        fakeNitro.enable = true;
        fakeProfileThemes.enable = true;
        favoriteEmojiFirst.enable = true;
        forceOwnerCrown.enable = true;
        fullSearchContext.enable = true;
        iLoveSpam.enable = true;
        imageFilename.enable = true;
        memberCount.enable = true;
        messageLatency.enable = true;
        messageLogger = {
          enable = true;
          ignoreBots = false;
        };
        newGuildSettings.enable = true;
        noDevtoolsWarning.enable = true;
        noF1.enable = true;
        noTrack.enable = true;
        noTypingAnimation.enable = true;
        noUnblockToJump.enable = true;
        permissionFreeWill.enable = true;
        permissionsViewer.enable = true;
        petpet.enable = true;
        platformIndicators.enable = true;
        replyTimestamp.enable = true;
        roleColorEverywhere.enable = true;
        sendTimestamps.enable = true;
        serverInfo.enable = true;
        settings.enable = true;
        showMeYourName = {
          enable = true;
          mode = "nick-user";
          friendNicknames = "dms";
          displayNames = false;
          inReplies = true;
        };
        showHiddenChannels.enable = true;
        showHiddenThings.enable = true;
        showTimeoutDuration.enable = true;
        silentTyping.enable = true;
        supportHelper.enable = true;
        validReply.enable = true;
        validUser.enable = true;
        webContextMenus.enable = true;
        webKeybinds.enable = true;
        webScreenShareFixes.enable = true;
        whoReacted.enable = true;
        biggerStreamPreview.enable = true;
      };

    };
    userPlugins = {
      removeChildishChannelNames = "github:matswuuu/vc-removeChildishChannelNames/d2c609ed22a78a9df37425c620158947e4fe5497";
      linuxScratch = ./linuxScratch;
      collapseChannelList = ./collapseChannelList;
      noDisplayNameStyles = ./noDisplayNameStyles;
    };
    extraConfig = {
      plugins = {
        removeChildishChannelNames.enable = true;
        linuxScratch.enable = true;
        collapseChannelList.enable = true;
        noDisplayNameStyles.enable = true;
      };
    };
  };
  cutefox.discord.wallpaperAlign = "left";
}
